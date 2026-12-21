open ReBindings
open Types

module Recorder = TeaserRecorder.Recorder
module Playback = TeaserPlayback
module Manifest = TeaserManifest
external identity: 'a => 'b = "%identity"

let normalizeSceneFloor = (floorRaw: string): option<string> => {
  TeaserOfflineCfrRendererSupport.normalizeSceneFloor(floorRaw)
}

let floorLevelsInUse = (scenes: array<scene>): array<string> => {
  TeaserOfflineCfrRendererSupport.floorLevelsInUse(scenes)
}

let signalIsAborted = signal =>
  switch signal {
  | Some(sig) => BrowserBindings.AbortSignal.aborted(sig)
  | None => false
  }

let waitForAnimationFrame = (): Promise.t<unit> =>
  Promise.make((resolve, _reject) => {
    ignore(ReBindings.Window.requestAnimationFrame(() => resolve()))
  })

let throwIfCancelled = (~signal: option<BrowserBindings.AbortSignal.t>=?) =>
  signal->Option.forEach(sig => {
    if BrowserBindings.AbortSignal.aborted(sig) {
      JsError.throwWithMessage("AbortError")
    }
  })

let hasRenderableSourceCanvas = (): bool =>
  switch Recorder.resolveSourceCanvas() {
  | Some(canvas) =>
    Dom.getWidth(canvas) > 0 &&
    Dom.getHeight(canvas) > 0 &&
    TeaserRecorderSupport.canvasHasPaintedPixels(canvas)
  | None => false
  }

let waitForRenderableCanvasStabilityOrAbort = async (
  ~sceneId: string,
  ~signal: option<BrowserBindings.AbortSignal.t>=?,
) => {
  let start = Date.now()
  let requiredStableFrames = 6
  let rec check = (stableFrames: int): Promise.t<bool> =>
    if signalIsAborted(signal) {
      Promise.resolve(false)
    } else if Date.now() -. start > 30000.0 {
      Logger.error(
        ~module_="TeaserLogic",
        ~message="WAIT_FOR_RENDERABLE_CANVAS_TIMEOUT",
        ~data=Some({"targetSceneId": sceneId, "stableFrames": stableFrames}),
        (),
      )
      Promise.resolve(false)
    } else {
      let nextStableFrames = if hasRenderableSourceCanvas() {
        stableFrames + 1
      } else {
        0
      }

      if nextStableFrames >= requiredStableFrames {
        Playback.wait(100)->Promise.then(_ => Promise.resolve(true))
      } else {
        waitForAnimationFrame()->Promise.then(_ => check(nextStableFrames))
      }
    }

  await check(0)
}

let waitForViewerReadyOrAbort = async (
  sceneId: string,
  ~signal: option<BrowserBindings.AbortSignal.t>=?,
) => {
  let start = Date.now()
  let rec check = async () => {
    throwIfCancelled(~signal?)
    if Date.now() -. start > 30000.0 {
      Logger.error(
        ~module_="TeaserLogic",
        ~message="WAIT_FOR_VIEWER_TIMEOUT",
        ~data=Some({"targetSceneId": sceneId}),
        (),
      )
      false
    } else {
      switch ViewerSystem.getActiveViewer()->Nullable.toOption {
      | Some(v) if Viewer.isLoaded(v) =>
        let currentId = ViewerSystem.Adapter.getMetaData(v, "sceneId")
        if currentId == Some(identity(sceneId)) {
          await waitForRenderableCanvasStabilityOrAbort(~sceneId, ~signal?)
        } else {
          await Playback.wait(100)
          await check()
        }
      | _ =>
        await Playback.wait(100)
        await check()
      }
    }
  }
  await check()
}

let forceLoadSceneAndWait = async (
  sceneId: string,
  ~getState: unit => state,
  ~dispatch: Actions.action => unit,
  ~signal: option<BrowserBindings.AbortSignal.t>=?,
) => {
  throwIfCancelled(~signal?)
  let stateNow = getState()
  let activeScenesNow = SceneInventory.getActiveScenes(stateNow.inventory, stateNow.sceneOrder)
  let sourceSceneId = Belt.Array.get(activeScenesNow, stateNow.activeIndex)->Option.map(s => s.id)
  Scene.Loader.loadNewScene(
    ~state=stateNow,
    ~dispatch,
    ~sourceSceneId?,
    ~targetSceneId=sceneId,
    ~isAnticipatory=false,
    ~signal?,
  )
  await Playback.wait(220)
  await waitForViewerReadyOrAbort(sceneId, ~signal?)
}

let sceneOverlayFor = (
  scenes: array<scene>,
  sceneId: string,
  visibleFloorIds: array<string>,
  ~marketing: option<TeaserRecorder.teaserMarketingOverlay>,
): TeaserRecorder.teaserHudOverlay =>
  TeaserOfflineCfrRendererSupport.sceneOverlayFor(scenes, sceneId, visibleFloorIds, ~marketing)

let marketingOverlayFromState = (state: state): option<TeaserRecorder.teaserMarketingOverlay> =>
  TeaserOfflineCfrRendererSupport.marketingOverlayFromState(state)

let renderWebMDeterministic = async (
  manifest: motionManifest,
  includeLogo: bool,
  ~getState: unit => state,
  ~dispatch: Actions.action => unit,
  ~signal: option<BrowserBindings.AbortSignal.t>=?,
  ~onProgress: option<(float, string, string) => unit>=?,
) => {
  let state = getState()
  let logoState = await Recorder.loadLogo(state.logo)
  let fps = if manifest.fps > 0 {
    manifest.fps->Belt.Int.toFloat
  } else {
    Constants.Teaser.frameRate->Belt.Int.toFloat
  }
  let targetFrameDurationMs = 1000.0 /. fps
  let totalDurationMs = Manifest.calculateTotalManifestDuration(manifest)
  let totalFrames = Belt.Float.toInt(totalDurationMs /. 1000.0 *. fps)

  let useDeterministicEncoder = ref(false)
  let started = if Recorder.deterministicEncodeAvailable() {
    let ok = Recorder.startDeterministicEncode(
      ~fps,
      ~width=Constants.Teaser.canvasWidth,
      ~height=Constants.Teaser.canvasHeight,
    )
    useDeterministicEncoder := ok
    ok
  } else {
    false
  }
  let started = if started {
    true
  } else {
    Recorder.startRecording(~deterministic=true, ())
  }

  if started {
    let state = getState()
    let scenes = SceneInventory.getActiveScenes(state.inventory, state.sceneOrder)
    let visibleFloorIds = floorLevelsInUse(scenes)
    let marketingOverlay = marketingOverlayFromState(state)
    let currentSceneId = ref("")
    let benchmarkFrames = Constants.Teaser.Processing.preflightSampleFrames
    let rollingThroughput = ref(0.0)

    // Deterministic teaser bootstrap: always lock the viewer to the manifest first shot
    // before frame capture starts, regardless of current editor scene.
    switch Belt.Array.get(manifest.shots, 0) {
    | Some(firstShot) =>
      let firstIdx = scenes->Belt.Array.getIndexBy(s => s.id == firstShot.sceneId)->Option.getOr(0)
      dispatch(
        Actions.SetActiveScene(
          firstIdx,
          firstShot.arrivalPose.yaw,
          firstShot.arrivalPose.pitch,
          None,
        ),
      )

      let isReady = switch ViewerSystem.getActiveViewer()->Nullable.toOption {
      | Some(v) if Viewer.isLoaded(v) =>
        let currentId = ViewerSystem.Adapter.getMetaData(v, "sceneId")
        currentId == Some(identity(firstShot.sceneId))
      | _ => false
      }

      if !isReady {
        let recovered = await forceLoadSceneAndWait(
          firstShot.sceneId,
          ~getState,
          ~dispatch,
          ~signal?,
        )
        if !recovered {
          JsError.throwWithMessage("ViewerReadyTimeout: " ++ firstShot.sceneId)
        }
      } else {
        let _ = await waitForViewerReadyOrAbort(firstShot.sceneId, ~signal?)
      }
      currentSceneId := firstShot.sceneId
    | None => ()
    }

    for frameIndex in 0 to totalFrames {
      throwIfCancelled(~signal?)
      let frameStart = Date.now()
      let t = Belt.Int.toFloat(frameIndex) /. fps *. 1000.0
      let frameState = Playback.getManifestStateAt(manifest, t)

      let isBenchmarking = frameIndex < benchmarkFrames
      let phaseName = isBenchmarking ? "Benchmarking" : "Rendering Frames"

      if frameState.sceneId != currentSceneId.contents {
        if currentSceneId.contents != "" {
          Recorder.internalState.contents.ghostCanvas->Option.forEach(Recorder.setSnapshot)
        }
        currentSceneId := frameState.sceneId
        let idx =
          scenes->Belt.Array.getIndexBy(s => s.id == currentSceneId.contents)->Option.getOr(0)
        dispatch(Actions.SetActiveScene(idx, frameState.pose.yaw, frameState.pose.pitch, None))

        let isReady = switch ViewerSystem.getActiveViewer()->Nullable.toOption {
        | Some(v) if Viewer.isLoaded(v) =>
          let currentId = ViewerSystem.Adapter.getMetaData(v, "sceneId")
          currentId == Some(identity(currentSceneId.contents))
        | _ => false
        }

        if !isReady {
          let recovered = await forceLoadSceneAndWait(
            currentSceneId.contents,
            ~getState,
            ~dispatch,
            ~signal?,
          )
          if !recovered {
            JsError.throwWithMessage("ViewerReadyTimeout: " ++ currentSceneId.contents)
          }
        } else {
          let _ = await waitForViewerReadyOrAbort(currentSceneId.contents, ~signal?)
        }
      }

      ViewerSystem.getActiveViewer()
      ->Nullable.toOption
      ->Option.forEach(v => {
        Viewer.setYaw(v, frameState.pose.yaw, false)
        Viewer.setPitch(v, frameState.pose.pitch, false)
        Viewer.setHfov(v, frameState.pose.hfov, false)
      })

      Recorder.setFadeOpacity(frameState.fadeOpacity)

      switch Recorder.resolveSourceCanvas() {
      | Some(sc) =>
        let overlay = sceneOverlayFor(
          scenes,
          frameState.sceneId,
          visibleFloorIds,
          ~marketing=marketingOverlay,
        )
        Recorder.renderFrame(sc, includeLogo, logoState, ~overlay)
        if useDeterministicEncoder.contents {
          let _ = Recorder.encodeDeterministicFrame(Recorder.getGhostCanvas(), frameIndex, fps)
          await Recorder.waitForEncoderQueue(6)
        } else {
          Recorder.requestDeterministicFrame()
        }
      | None => ()
      }

      let workDuration = Date.now() -. frameStart
      let remainingFrameBudget = targetFrameDurationMs -. workDuration
      if remainingFrameBudget > 0.0 {
        await Playback.wait(Math.Int.max(1, Belt.Float.toInt(remainingFrameBudget)))
      }

      let actualDuration = Date.now() -. frameStart
      if frameIndex == 0 {
        rollingThroughput := actualDuration
      } else {
        let alpha = Constants.Teaser.Processing.progressSmoothingAlpha
        rollingThroughput := rollingThroughput.contents *. (1.0 -. alpha) +. actualDuration *. alpha
      }

      if mod(frameIndex, 12) == 0 || isBenchmarking {
        let pct = Belt.Int.toFloat(frameIndex) /. Belt.Int.toFloat(totalFrames) *. 100.0
        let framesLeft = totalFrames - frameIndex
        let etaMs = Belt.Int.toFloat(framesLeft) *. rollingThroughput.contents
        let etaStr = frameIndex > 0 ? EtaSupport.formatEtaMs(etaMs) : "Estimating..."
        onProgress->Option.forEach(cb =>
          cb(
            pct,
            "Rendering frame " ++
            Belt.Int.toString(frameIndex) ++
            " / " ++
            Belt.Int.toString(totalFrames) ++
            "|" ++
            etaStr,
            phaseName,
          )
        )
      }
    }

    onProgress->Option.forEach(cb => cb(98.0, "Encoding container...|Almost done", "Encoding WebM"))
    if useDeterministicEncoder.contents {
      await Recorder.finishDeterministicEncode()
    } else {
      Recorder.stopRecording()
      await Playback.wait(500)
    }
    true
  } else {
    false
  }
}
