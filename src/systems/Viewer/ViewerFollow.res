open ReBindings
open Types

let linkingDeadZone = 0.35
let lastMirrorSyncMs = ref(0.0)
let linkingYawSensitivity = 2.0
let linkingPitchSensitivity = 1.3

let isInsideDeadZone = (startPt, lastMouse) => {
  switch (startPt, lastMouse) {
  | (Some(st), Some(ev)) =>
    let d = Math.sqrt(
      (Belt.Int.toFloat(Dom.clientX(ev)) -. st["x"]) ** 2.0 +.
        (Belt.Int.toFloat(Dom.clientY(ev)) -. st["y"]) ** 2.0,
    )
    if d > 150.0 {
      (false, true)
    } else {
      (true, false)
    }
  | (Some(_), None) => (true, false)
  | _ => (false, false)
  }
}

let rec updateFollowLoop = (~getState: unit => state) => {
  let busy =
    Dom.getElementById("processing-ui")
    ->Nullable.toOption
    ->Option.map(el => !(Dom.classList(el)->Dom.ClassList.contains("hidden")))
    ->Option.getOr(false)
  if !busy {
    let vOpt = ViewerPool.getActiveViewer()
    let s = getState()

    /* When link mode ends the camera stays where the user left it, so the state
    mirror is written from the viewer before anything compares against it.
    Without this the mirror keeps the value from before link mode and the next
    scene load snaps the view back (ViewerManagerSceneLoad orientation sync). */
    if ViewerState.state.contents.lastIsLinking && !s.isLinking {
      /* Any route out of link mode clears the centre, so the follow loop is
      inert until the next stage click re-centres it. Only the rail-button exit
      used to clear it; after an Escape the stale centre survived, and the mouse
      travelling back from the rail to the stage counted as an edge-pan and
      moved the camera about ten degrees before the next click landed. */
      ViewerState.state := {...ViewerState.state.contents, linkingStartPoint: Nullable.null}
      vOpt->Option.forEach(v =>
        AppContext.getBridgeDispatch()(
          Actions.SetActiveScene(
            s.activeIndex,
            Viewer.getYaw(v),
            Viewer.getPitch(v),
            Some({type_: Cut, targetHotspotIndex: -1, fromSceneName: None}),
          ),
        )
      )
    }
    if ViewerState.state.contents.lastIsLinking != s.isLinking {
      ViewerState.state := {...ViewerState.state.contents, lastIsLinking: s.isLinking}
    }
    let scenes = SceneInventory.getActiveScenes(s.inventory, s.sceneOrder)
    let hasHotspots = if s.activeIndex >= 0 && s.activeIndex < Array.length(scenes) {
      scenes[s.activeIndex]
      ->Option.map(sc => Array.length(sc.hotspots) > 0)
      ->Option.getOr(false)
    } else {
      false
    }
    let fsmBusy = switch Nullable.toOption(ViewerAdapter.asAny(s)["navigationState"]) {
    | Some(ns) =>
      switch ns["navigationFsm"] {
      | Preloading(_) | Transitioning(_) | Stabilizing(_) => true
      | _ => false
      }
    | None => false
    }

    if (
      !ViewerState.state.contents.followLoopActive || vOpt == None || (!s.isLinking && !hasHotspots)
    ) {
      if !fsmBusy {
        Dom.getElementById("viewer-hotspot-lines")
        ->Nullable.toOption
        ->Option.forEach(el => Dom.setTextContent(el, ""))
      }
      ViewerState.state := {...ViewerState.state.contents, followLoopActive: false}
    } else {
      if s.isLinking {
        let startPt = ViewerState.state.contents.linkingStartPoint->Nullable.toOption
        let lastMouse = ViewerState.state.contents.lastMouseEvent->Nullable.toOption
        let (insideDzRaw, _shouldReset) = isInsideDeadZone(startPt, lastMouse)

        /* No start point means no interaction has begun on the stage yet, so the
        camera stays put: entering link mode must not pan on its own. The centre
        is the stage point of the current placement (set on the first click) and
        is not cleared while the mouse is away, so edge-panning still works until
        the next placement re-centres it. */
        let insideDz = switch startPt {
        | None => true
        | Some(_) => insideDzRaw
        }

        let yb = ViewerLogic.getBoost(ViewerState.state.contents.mouseVelocityX)
        let pb = ViewerLogic.getBoost(ViewerState.state.contents.mouseVelocityY)
        let yd = insideDz
          ? 0.0
          : ViewerLogic.getEdgePower(ViewerState.state.contents.mouseXNorm, linkingDeadZone) *.
            linkingYawSensitivity *.
            (1.0 +. yb)
        let pd = insideDz
          ? 0.0
          : -.ViewerLogic.getEdgePower(ViewerState.state.contents.mouseYNorm, linkingDeadZone) *.
            linkingPitchSensitivity *.
            (1.0 +. pb)
        ViewerState.state := {
            ...ViewerState.state.contents,
            lastAppliedYaw: Nullable.null,
            lastAppliedPitch: Nullable.null,
          }
        vOpt->Option.forEach(v => {
          if yd != 0.0 {
            Viewer.setYaw(v, Viewer.getYaw(v) +. yd, false)
          }
          if pd != 0.0 {
            Viewer.setPitch(v, Viewer.getPitch(v) +. pd, false)
          }
        })
        /* The mirror tracks the camera while it moves, so a reader gets the
        current view rather than the previous action. Throttled: the loop runs
        per frame, the mirror does not need to. */
        let nowMs = Date.now()
        if (yd != 0.0 || pd != 0.0) && nowMs -. lastMirrorSyncMs.contents > 250.0 {
          lastMirrorSyncMs := nowMs
          vOpt->Option.forEach(v =>
            AppContext.getBridgeDispatch()(
              Actions.SetActiveScene(
                s.activeIndex,
                Viewer.getYaw(v),
                Viewer.getPitch(v),
                Some({type_: Cut, targetHotspotIndex: -1, fromSceneName: None}),
              ),
            )
          )
        }
      }
      if NavigationSupervisor.isIdle() {
        let me = ViewerState.state.contents.lastMouseEvent->Nullable.toOption
        vOpt->Option.forEach(v => {
          try {HotspotLine.updateLines(v, s, ~mouseEvent=?me, ())} catch {
          | _ => ()
          }
        })
      }
      let _ = Window.requestAnimationFrame(() => updateFollowLoop(~getState))
    }
  }
}
