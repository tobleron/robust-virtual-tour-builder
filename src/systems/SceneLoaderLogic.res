/* src/systems/SceneLoader.res - Consolidated Scene Loading System */
open Types
open Actions

/* --- Config --- */

let blankPanorama = "/images/blank-panorama.svg"

let getHotspots = (scene: scene, ~state, ~dispatch) =>
  scene.hotspots->Belt.Array.mapWithIndex((idx, h) => {
    HotspotManager.createHotspotConfig(~hotspot=h, ~index=idx, ~state, ~scene, ~dispatch)
  })

let isMissingPanoramaFile = (f: Types.file) => {
  switch f {
  | Url(u) => u == ""
  | Blob(_) | File(_) => false
  }
}

let resolveScenePanoramaFile = (scene: scene): Types.file => {
  if !isMissingPanoramaFile(scene.file) {
    scene.file
  } else {
    switch scene.originalFile {
    | Some(f) if !isMissingPanoramaFile(f) => f
    | _ =>
      switch scene.tinyFile {
      | Some(f) if !isMissingPanoramaFile(f) => f
      | _ => scene.file
      }
    }
  }
}

/* The address the viewer is actually handed for this scene. */
let panoramaSourceUrl = (scene: scene): string =>
  SceneCache.getSourceUrl(scene.id, resolveScenePanoramaFile(scene))

/* Only an address can be gone: a panorama held as a file or a blob is in
   memory, so there is nothing for the network to fail at. */
let panoramaProbeUrl = (scene: scene): option<string> =>
  switch resolveScenePanoramaFile(scene) {
  | Url(u) if u != "" => Some(SceneCache.getSourceUrl(scene.id, Url(u)))
  | _ => None
  }

/* The address the load path should check before it starts a transition. None
   when there is nothing to check: not an address, already known gone (the
   config hands pannellum the blank panorama), or already seen to load. */
let panoramaToProbe = (scene: scene): option<string> =>
  switch panoramaProbeUrl(scene) {
  | Some(url) if !ViewerMissingImages.isMissing(url) && !ViewerMissingImages.isVerified(url) =>
    Some(url)
  | _ => None
  }

let resolveArrivalView = (~state: state, ~scene: scene): option<viewFrame> => {
  switch state.navigationState.navigation {
  | Navigating(journey) =>
    let activeScenes = SceneInventory.getActiveScenes(state.inventory, state.sceneOrder)
    switch Belt.Array.get(activeScenes, journey.targetIndex) {
    | Some(targetScene) if targetScene.id == scene.id =>
      Some({
        yaw: journey.arrivalYaw,
        pitch: journey.arrivalPitch,
        hfov: journey.arrivalHfov,
      })
    | _ => None
    }
  | _ => None
  }
}

let makeSceneConfig = (scene: scene, ~state, ~dispatch) => {
  let fileForLoad = resolveScenePanoramaFile(scene)
  let url = SceneCache.getSourceUrl(scene.id, fileForLoad)
  let arrivalView = resolveArrivalView(~state, ~scene)
  let initialYaw = arrivalView->Option.map(v => v.yaw)->Option.getOr(state.activeYaw)
  let initialPitch = arrivalView->Option.map(v => v.pitch)->Option.getOr(state.activePitch)
  let initialHfov =
    arrivalView->Option.map(v => v.hfov)->Option.getOr(ViewerSystem.getCorrectHfov())
  let panorama = if url != "" && ViewerMissingImages.isMissing(url) {
    Logger.warn(
      ~module_="SceneLoader",
      ~message="MISSING_PANORAMA_SOURCE_SUBSTITUTED_BLANK",
      ~data=Some({"id": scene.id}),
      (),
    )
    blankPanorama
  } else if url == "" {
    Logger.error(
      ~module_="SceneLoader",
      ~message="MISSING_PANORAMA_SOURCE_FALLBACK_BLANK",
      ~data=Some({"id": scene.id}),
      (),
    )
    blankPanorama
  } else {
    url
  }
  Logger.debug(
    ~module_="SceneLoader",
    ~message="PREPARING_SCENE_INNER",
    ~data={"id": scene.id, "url": url},
    (),
  )
  {
    "panorama": panorama,
    "hotSpots": getHotspots(scene, ~state, ~dispatch),
    "yaw": initialYaw,
    "pitch": initialPitch,
    "hfov": initialHfov,
  }
}

let makeInitialConfig = (scene: scene, ~state, ~dispatch) => {
  let inner = makeSceneConfig(scene, ~state, ~dispatch)
  let (tripodMinPitch, tripodMaxPitch) = if state.tripodDeadZoneEnabled {
    ViewerTripodDeadZone.safePitchBoundsForViewport(~hfov=Constants.globalMaxHfov)
  } else {
    (-90.0, 90.0)
  }
  {
    "default": {"firstScene": scene.id},
    "scenes": Dict.fromArray([(scene.id, inner)]),
    "autoLoad": true,
    "hfov": Constants.globalMaxHfov,
    "minHfov": Constants.globalMinHfov,
    "maxHfov": Constants.globalMaxHfov,
    "minPitch": tripodMinPitch,
    "maxPitch": tripodMaxPitch,
    "mouseZoom": false,
    "doubleClickZoom": false,
    "keyboardZoom": false,
    "showZoomCtrl": false,
  }
}

let backgroundViewerConfig = () => {
  {
    "panorama": blankPanorama,
    "hotSpots": [],
    "autoLoad": false,
    "hfov": Constants.globalMaxHfov,
    "minHfov": Constants.globalMinHfov,
    "maxHfov": Constants.globalMaxHfov,
    "minPitch": -90.0,
    "maxPitch": 90.0,
    "mouseZoom": false,
    "doubleClickZoom": false,
    "keyboardZoom": false,
    "showZoomCtrl": false,
  }
}

/* --- Events --- */

let isStaleTask = (~taskId: option<string>=?, ~signal: option<BrowserBindings.AbortSignal.t>=?) => {
  let taskMismatch = switch taskId {
  | Some(tid) => !NavigationSupervisor.isCurrentTaskId(tid)
  | None => false
  }
  let signalAborted = switch signal {
  | Some(s) => BrowserBindings.AbortSignal.aborted(s)
  | None => false
  }
  taskMismatch || signalAborted
}

@get @return(nullable) external containerIdFromValue: 'a => option<string> = "container"
external boolToUnknown: bool => unknown = "%identity"
external idToUnknown: string => unknown = "%identity"

let onSceneLoad = (
  ~dispatch,
  v,
  loadedScene: scene,
  ~taskId: option<string>=?,
  ~signal: option<BrowserBindings.AbortSignal.t>=?,
) => {
  if isStaleTask(~taskId?, ~signal?) {
    Logger.debug(
      ~module_="SceneLoader",
      ~message="STALE_SCENE_LOAD_IGNORED",
      ~data=Some({"sceneId": loadedScene.id, "taskId": taskId->Option.getOr("none")}),
      (),
    )
    ()
  } else {
    let vId = containerIdFromValue(v)->Option.getOr("")
    let entry = ViewerSystem.Pool.pool.contents->Belt.Array.getBy(e => e.containerId == vId)
    entry->Option.forEach(e => {
      e.instance->Option.forEach(inst => {
        ViewerSystem.Adapter.setMetaData(inst, "isLoaded", boolToUnknown(true))
        ViewerSystem.Adapter.setMetaData(inst, "sceneId", idToUnknown(loadedScene.id))
      })
    })
    ViewerSystem.Pool.setCleanupTimeout(vId, None)

    switch taskId {
    | Some(tid) => NavigationSupervisor.transitionTo(tid, Swapping(tid, loadedScene.id))
    | None => ()
    }

    dispatch(DispatchNavigationFsmEvent(TextureLoaded({targetSceneId: loadedScene.id})))
  }
}

let onSceneError = (
  ~dispatch,
  msg,
  targetSceneId,
  ~taskId: option<string>=?,
  ~signal: option<BrowserBindings.AbortSignal.t>=?,
) => {
  if isStaleTask(~taskId?, ~signal?) {
    Logger.debug(
      ~module_="SceneLoader",
      ~message="STALE_SCENE_ERROR_IGNORED",
      ~data=Some({"targetId": targetSceneId, "taskId": taskId->Option.getOr("none")}),
      (),
    )
    ()
  } else {
    Logger.error(
      ~module_="SceneLoader",
      ~message="LOAD_ERROR",
      ~data={"error": msg, "targetId": targetSceneId},
      (),
    )

    /* A context created before the GPU process was ready reports
       MAX_TEXTURE_SIZE 0, and Pannellum refuses every panorama with "this
       panorama is too big for your device". Measured on CI: that message at the
       load, and 8192 from a fresh context in the same page minutes later - so the
       GPU was fine and that one context was not. The viewer then never reports
       ready, which is what leaves the teaser waiting out its 30 seconds and the
       simulation without its completion state.
       Named here, where the refusal is actually visible, so the next red says
       which condition it is instead of needing the archaeology that found it.
       The automatic re-create is deliberately not in this change: it belongs on
       the scene-load path and it needs a test that can force the condition, and
       shipping an untested destroy-and-reload of the viewer is worse than naming
       the condition first. */
    if
      msg->String.includes("too big for your device") ||
      msg->String.includes("maximum supported size")
    {
      Logger.error(
        ~module_="SceneLoader",
        ~message="SCENE_LOAD_ZERO_CAPABILITY_CONTEXT",
        ~data={
          "targetId": targetSceneId,
          "detail": "the viewer's context cannot hold a texture; every panorama is refused until it is re-created",
        },
        (),
      )
      let _ = %raw(`(function (targetId, detail) {
        try {
          var h = window.__VTB_VIEWER_CONTEXT__ || (window.__VTB_VIEWER_CONTEXT__ = []);
          h.push({targetId: targetId, detail: detail, t: Date.now()});
          if (h.length > 50) h.shift();
        } catch (e) {}
        return 0;
      })`)(targetSceneId, "scene-load refused for texture size")
      ()
    }

    switch taskId {
    | Some(tid) => NavigationSupervisor.abort(tid)
    | None => ()
    }

    /* The viewer's own text can be a bare status or a browser error string; a
       person needs a sentence. */
    NotificationManager.dispatch({
      id: "",
      importance: Error,
      context: Operation("scene_loader"),
      message: NotificationTypes.truncateForToast(ApiErrorMessage.toUserMessage(msg)),
      details: None,
      action: None,
      duration: NotificationTypes.defaultTimeoutMs(Error),
      dismissible: true,
      createdAt: Date.now(),
    })
    dispatch(DispatchNavigationFsmEvent(LoadTimeout))
  }
}

/* --- Reuse --- */

let findReusableInstance = (pathRequest: pathRequest, targetIdx: int): option<
  ViewerSystem.Adapter.t,
> => {
  let targetSceneId = pathRequest.scenes[targetIdx]->Option.map(s => s.id)
  ViewerSystem.Pool.pool.contents
  ->Belt.Array.getBy(v => {
    v.instance
    ->Option.map(inst => {
      let metaId = ViewerSystem.Adapter.getMetaData(inst, "sceneId")
      metaId == targetSceneId->Option.map(idToUnknown)
    })
    ->Option.getOr(false)
  })
  ->Option.flatMap(v => v.instance)
}
