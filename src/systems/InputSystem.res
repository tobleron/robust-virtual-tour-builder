/* src/systems/InputSystem.res */

open ReBindings
open ViewerState
open Actions
open Types

let normalizeMouseCoords = (e: Dom.event, element: Dom.element) => {
  let rect = Dom.getBoundingClientRect(element)
  let clientX = Belt.Int.toFloat(Dom.clientX(e))
  let clientY = Belt.Int.toFloat(Dom.clientY(e))

  let x = clientX -. rect.left
  let y = clientY -. rect.top

  {
    "x": x,
    "y": y,
    "xNorm": x /. rect.width *. 2.0 -. 1.0,
    "yNorm": (y +. Constants.linkingRodHeight) /. rect.height *. 2.0 -. 1.0,
    "width": rect.width,
    "height": rect.height,
  }
}

let lastMirrorSyncMs = ref(0.0)

let handleMouseMove = (~getState: unit => state, ~dispatch, e: Dom.event) => {
  ViewerState.state := {...ViewerState.state.contents, lastMouseEvent: Nullable.make(e)}

  let stage = Dom.getElementById("viewer-stage")
  switch Nullable.toOption(stage) {
  | Some(el) =>
    let coords = normalizeMouseCoords(e, el)

    ViewerState.state := {
        ...ViewerState.state.contents,
        mouseXNorm: coords["xNorm"],
        mouseYNorm: coords["yNorm"],
      }

    // Physics Update
    CursorPhysics.calculateVelocity(coords["x"], coords["y"])

    // Rod UI Update
    let currentState = getState()
    CursorPhysics.updateRodPosition(~getState, coords["x"], coords["y"], currentState.isLinking)

    /* A drag pans the viewer without going through the follow loop, so nothing
    else writes the mirror while the pointer moves. A stale mirror is not just a
    wrong number: the scene-sync hook sees the viewer disagree with it and pushes
    the camera back, which is why a drag with a hotspot in the scene looked like
    it did not move the camera at all. Throttled to one write per 250ms. */
    let nowMs = Date.now()
    if nowMs -. lastMirrorSyncMs.contents > 250.0 {
      switch Nullable.toOption(ViewerSystem.getActiveViewer()) {
      | Some(v) =>
        let yaw = Viewer.getYaw(v)
        let pitch = Viewer.getPitch(v)
        let s = getState()
        /* The mirror only. The session view has one writer - the settle path in
           ViewerAdapter - because a throttled sample queued during a drag used
           to land after the settle write and put the older value back, which is
           why the restore always equalled the last throttled step. */
        if Math.abs(yaw -. s.activeYaw) > 0.01 || Math.abs(pitch -. s.activePitch) > 0.01 {
          lastMirrorSyncMs := nowMs
          dispatch(
            Actions.UpdateViewMirror(yaw, pitch),
          )
        }
      | None => ()
      }
    }

  | None => ()
  }
}

let handleKeyDown = (~getState: unit => state, ~dispatch, e) => {
  let key = Dom.key(e)
  let ctrlKey = Dom.ctrlKey(e)
  let shiftKey = Dom.shiftKey(e)

  /* Whoever handles the key first says so on the event. A menu that closed
  itself on this press has consumed it, so the press must not also leave link
  mode: that was the whole first-press-costs-the-mode bug. */
  let keyWasHandled = EscapeGate.takeConsumed()

  if key == "Escape" && !keyWasHandled {
    // 0. Handle Link Cancellation, one layer per press: menu (handled on the
    // event before this point), then an open destination input, then a pending
    // waypoint, then the mode itself.
    let storeState = getState()
    let linkInputOpen = %raw(`Boolean(document.getElementById('link-target'))`)
    if storeState.isLinking && linkInputOpen {
      /* The destination dialog owns this press: it closes itself and leaves
         the mode running. */
      ()
    } else if storeState.isLinking && storeState.linkDraft->Option.isSome {
      dispatch(ClearLinkDraft)
      NotificationManager.dispatch({
        id: "",
        importance: Info,
        context: Operation("input_system"),
        message: "Waypoint Cancelled",
        details: None,
        action: None,
        duration: NotificationTypes.defaultTimeoutMs(Info),
        dismissible: true,
        createdAt: Date.now(),
      })
    } else if storeState.isLinking {
      dispatch(StopLinking)
      NotificationManager.dispatch({
        id: "",
        importance: Info,
        context: Operation("input_system"),
        message: "Link Cancelled",
        details: None,
        action: None,
        duration: NotificationTypes.defaultTimeoutMs(Info),
        dismissible: true,
        createdAt: Date.now(),
      })
    }

    // 0a. Handle Moving Hotspot Cancellation
    switch storeState.movingHotspot {
    | Some(_) =>
      dispatch(StopMovingHotspot)
      NotificationManager.dispatch({
        id: "",
        importance: Info,
        context: Operation("input_system"),
        message: "Move Cancelled",
        details: None,
        action: None,
        duration: NotificationTypes.defaultTimeoutMs(Info),
        dismissible: true,
        createdAt: Date.now(),
      })
    | None => ()
    }

    // 0b. Handle Navigation Interruption
    switch storeState.navigationState.navigationFsm {
    | IdleFsm | ErrorFsm(_) => ()
    | _ =>
      // Check if Supervisor is managing this navigation
      switch NavigationSupervisor.getCurrentTask() {
      | Some(task) =>
        // Abort via Supervisor (which handles FSM dispatch and AbortController)
        NavigationSupervisor.abort(task.token.id)
      | None =>
        // Fallback: Direct FSM dispatch for non-Supervisor navigations
        dispatch(Actions.DispatchNavigationFsmEvent(Aborted))
      }
    }

    // 0c. Handle Simulation (AutoPilot) Interruption
    if storeState.simulation.status == Running {
      Logger.info(
        ~module_="InputSystem",
        ~message="ESC_ABORT_SIMULATION",
        ~data=Some({"journeyId": storeState.simulation.autoPilotJourneyId}),
        (),
      )
      Scene.Switcher.cancelNavigation()
      dispatch(StopAutoPilot)
    }

    // 0d. Handle Teaser Recording Interruption
    if storeState.isTeasing {
      Logger.info(~module_="InputSystem", ~message="ESC_ABORT_TEASER", ())
      // Force-clear any teaser/snapshot visual overlays immediately to avoid stuck dim states.
      TeaserRecorder.Recorder.setFadeOpacity(0.0)
      TeaserRecorder.Recorder.stopRecording()
      switch ReBindings.Dom.getElementById("viewer-snapshot-overlay") {
      | Nullable.Value(el) =>
        ReBindings.Dom.ClassList.remove(ReBindings.Dom.classList(el), "snapshot-visible")
      | _ => ()
      }
      dispatch(SetIsTeasing(false))
      dispatch(StopAutoPilot)
    }

    // 1. Close Modals
    let closeBtn = Dom.getElementById("btn-close-style")
    switch Nullable.toOption(closeBtn) {
    | Some(btn) => Dom.click(btn)
    | None => ()
    }

    // 2. Hide Context Menu
    let contextMenu = Dom.getElementById("context-menu")
    switch Nullable.toOption(contextMenu) {
    | Some(m) => Dom.ClassList.add(Dom.classList(m), "hidden")
    | None => ()
    }

    // 3. Cancel any active sidebar operation (Save / Export / Teaser)
    EventBus.dispatch(CancelActiveOperation)
  }

  if key == "Enter" {
    Logger.debug(~module_="InputSystem", ~message="ENTER_KEY_PRESSED", ())
    LinkEditorLogic.handleEnter(~getState)
  }

  // 3. Debug Toggle
  if ctrlKey && shiftKey && (key == "D" || key == "d") {
    let _ = %raw(`
      (function() {
        if (window.DEBUG && typeof window.DEBUG.toggle === 'function') {
          window.DEBUG.toggle();
        }
      })()
    `)
  }

  // 4. Notification Shortcuts (e.g., U for undo)
  if !ctrlKey && !shiftKey && !Dom.isInput(Dom.getActiveElement()) {
    let _ = NotificationManager.handleShortcut(key)
  }
}

let initInputSystem = (~getState: unit => state, ~dispatch) => {
  Logger.initialized(~module_="InputSystem")
  Logger.debug(~module_="InputSystem", ~message="KEYBOARD_LISTENERS_ATTACHED", ())
  let keyDown = e => handleKeyDown(~getState, ~dispatch, e)
  Window.addEventListener("keydown", keyDown)
  () => Window.removeEventListener("keydown", keyDown)
}
