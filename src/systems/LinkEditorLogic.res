/* src/systems/LinkEditorLogic.res */

open ReBindings

open Types
open Actions

let getStateRef: ref<unit => state> = ref(AppContext.getBridgeState)
let dispatchRef: ref<unit => action => unit> = ref(AppContext.getBridgeDispatch)

let configure = (~getState: unit => state, ~dispatch: action => unit) => {
  getStateRef := getState
  dispatchRef := (() => dispatch)
}

let useStartLinkingEffect = (draftOpt: option<linkDraft>) => {
  React.useEffect1(() => {
    switch draftOpt {
    | Some(d) if d.retargetHotspot == None => // Normal Add-Link flow only
      ()
    | _ => ()
    }
    None
  }, [draftOpt])
}

let useRetargetModalListener = () => {
  let dispatch = dispatchRef.contents()
  let getState = getStateRef.contents

  React.useEffect0(() => {
    let unsubscribe = EventBus.subscribe(event => {
      switch event {
      | TriggerRetargetModal(d) =>
        LinkModal.showLinkModal(
          ~pitch=d.pitch,
          ~yaw=d.yaw,
          ~camPitch=d.camPitch,
          ~camYaw=d.camYaw,
          ~camHfov=d.camHfov,
          ~linkDraft=Nullable.make(d),
          ~getState,
          ~dispatch,
          (),
        )
      | _ => ()
      }
    })
    Some(unsubscribe)
  })
}

let handleStageClickInner = (e: Dom.event) => {
  let currentState = getStateRef.contents()
  let isModifier = Dom.altKey(e) || Dom.metaKey(e)
  let isNavBusy =
    currentState.navigationState.navigation != Idle ||
      currentState.navigationState.navigationFsm != IdleFsm

  /* A click that does nothing should say why. The info-level traces below are
  not forwarded to the CI console, so a declined click was invisible there. */
  if (
    !(currentState.isLinking || isModifier) ||
    currentState.simulation.status == Running ||
    isNavBusy
  ) {
    Logger.warn(
      ~module_="LinkEditorLogic",
      ~message="STAGE_CLICK_DECLINED",
      ~data=Some({
        "isLinking": currentState.isLinking,
        "isModifier": isModifier,
        "simRunning": currentState.simulation.status == Running,
        "isNavBusy": isNavBusy,
      }),
      (),
    )
  }

  if (
    (currentState.isLinking || isModifier) &&
    currentState.simulation.status != Running &&
    !isNavBusy
  ) {
    let viewer = ViewerSystem.getActiveViewer()
    let activeVp = ViewerSystem.Pool.getActive()

    Logger.info(
      ~module_="LinkEditorLogic",
      ~message="CAPTURE_VIEW_ATTEMPT",
      ~data=Some({
        "viewerId": activeVp->Option.map(v => v.id)->Option.getOr("none"),
        "container": activeVp->Option.map(v => v.containerId)->Option.getOr("none"),
        "isLinking": currentState.isLinking,
      }),
      (),
    )

    switch Nullable.toOption(viewer) {
    | Some(v) =>
      // Offset click by linkingRodHeight to match visual tip (v4.2.18 behavior)
      let mockEvent = {
        "clientX": Belt.Int.toFloat(Dom.clientX(e)),
        "clientY": Belt.Int.toFloat(Dom.clientY(e)) +. Constants.linkingRodHeight,
      }
      let coords = Viewer.mouseEventToCoords(v, mockEvent)
      let pitchOpt = Belt.Array.get(coords, 0)
      let yawOpt = Belt.Array.get(coords, 1)

      switch (pitchOpt, yawOpt) {
      | (Some(pitch), Some(yaw)) =>
        Logger.debug(
          ~module_="LinkEditorLogic",
          ~message="STAGE_CLICK_LINKING",
          ~data=Some({"pitch": pitch, "yaw": yaw}),
          (),
        )

        let draft = currentState.linkDraft

        switch draft {
        | None =>
          let hfov = Viewer.getHfov(v)
          let camPitch = Viewer.getPitch(v)
          let camYaw = Viewer.getYaw(v)

          /* Centre the placement dead zone on the stage point where this
          interaction began, so the follow loop cannot pan the camera while the
          click that places the link is still happening. */
          ViewerState.state := {
            ...ViewerState.state.contents,
            linkingStartPoint: Nullable.make({
              "x": Belt.Int.toFloat(Dom.clientX(e)),
              "y": Belt.Int.toFloat(Dom.clientY(e)),
            }),
          }

          let initialDraft = {
            yaw,
            pitch,
            camYaw,
            camPitch,
            camHfov: hfov,
            intermediatePoints: None,
            retargetHotspot: None,
          }

          if isModifier {
            dispatchRef.contents()(Actions.StartLinking(Some(initialDraft)))
            LinkModal.showLinkModal(
              ~pitch,
              ~yaw,
              ~camPitch,
              ~camYaw,
              ~camHfov=hfov,
              ~linkDraft=Nullable.make(initialDraft),
              ~getState=getStateRef.contents,
              ~dispatch=dispatchRef.contents(),
              (),
            )
          } else {
            dispatchRef.contents()(Actions.StartLinking(Some(initialDraft)))

            // Force update lines immediately for the very first click
            let mockState = {...currentState, linkDraft: Some(initialDraft)}
            HotspotLine.updateLines(v, mockState, ~mouseEvent=e, ())
          }

        | Some(d) =>
          let currentPoints = switch d.intermediatePoints {
          | Some(pts) => pts
          | None => []
          }
          let camPitch = Viewer.getPitch(v)
          let camYaw = Viewer.getYaw(v)
          let camHfov = Viewer.getHfov(v)

          let newPoint: Types.linkDraft = {
            yaw,
            pitch,
            camYaw,
            camPitch,
            camHfov,
            intermediatePoints: None,
            retargetHotspot: None,
          }

          let newPoints = Belt.Array.concat(currentPoints, [newPoint])

          let updatedDraft = {...d, intermediatePoints: Some(newPoints)}
          dispatchRef.contents()(Actions.UpdateLinkDraft(updatedDraft))

          // Force update lines immediately
          let mockState = {...currentState, linkDraft: Some(updatedDraft)}
          HotspotLine.updateLines(v, mockState, ~mouseEvent=e, ())
        }
      | _ => Logger.warn(~module_="LinkEditorLogic", ~message="STAGE_CLICK_INVALID_COORDS", ())
      }
    | None => Logger.warn(~module_="LinkEditorLogic", ~message="NO_ACTIVE_VIEWER", ())
    }
    true->ignore
  } else {
    false->ignore
  }
}

let handleStageClick = (e: Dom.event) => {
  if ViewerState.state.contents.ignoreNextStageClick {
    ViewerState.state := {...ViewerState.state.contents, ignoreNextStageClick: false}
    Logger.debug(
      ~module_="LinkEditorLogic",
      ~message="STAGE_CLICK_IGNORED_AFTER_DRAG",
      ~data=Some({"isLinking": getStateRef.contents().isLinking}),
      (),
    )
  } else {
    handleStageClickInner(e)
  }
}

let handleStagePointerDown = (e: Dom.event) => {
  let currentState = getStateRef.contents()
  if currentState.isLinking && currentState.simulation.status != Running {
    Logger.debug(
      ~module_="LinkEditorLogic",
      ~message="POINTER_DOWN_CAPTURE",
      ~data=Some({"action": "stopPropagation"}),
      (),
    )
    Dom.stopPropagation(e)
  }
}

let handleEnter = (~getState: unit => state=getStateRef.contents) => {
  let currentState = getState()

  if currentState.isLinking && currentState.simulation.status != Running {
    let isNavBusy =
      currentState.navigationState.navigation != Idle ||
        currentState.navigationState.navigationFsm != IdleFsm

    if isNavBusy {
      Logger.warn(~module_="LinkEditorLogic", ~message="ENTER_IGNORED_NAV_BUSY", ())
    } else {
      let viewer = ViewerSystem.getActiveViewer()

      switch (Nullable.toOption(viewer), currentState.linkDraft) {
      | (Some(v), Some(d)) =>
        let camPitch = Viewer.getPitch(v)
        let camYaw = Viewer.getYaw(v)
        let camHfov = Viewer.getHfov(v)

        // Use the LAST point in the draft as the hotspot position if available
        let (finalPitch, finalYaw) = switch d.intermediatePoints {
        | Some(points) =>
          let count = Belt.Array.length(points)
          if count > 0 {
            switch Belt.Array.get(points, count - 1) {
            | Some(lastPoint) => (lastPoint.pitch, lastPoint.yaw)
            | None => (d.pitch, d.yaw)
            }
          } else {
            (d.pitch, d.yaw)
          }
        | None => (d.pitch, d.yaw)
        }

        LinkModal.showLinkModal(
          ~pitch=finalPitch,
          ~yaw=finalYaw,
          ~camPitch,
          ~camYaw,
          ~camHfov,
          ~linkDraft=Nullable.make(d),
          ~getState=getStateRef.contents,
          ~dispatch=dispatchRef.contents(),
          (),
        )
      | _ =>
        // If no draft (no clicks yet), we could either ignore or use center.
        if currentState.linkDraft == None {
          NotificationManager.dispatch({
            id: "",
            importance: Warning,
            context: Operation("link_editor"),
            message: "Add at least one point before saving.",
            details: None,
            action: None,
            duration: NotificationTypes.defaultTimeoutMs(Warning),
            dismissible: true,
            createdAt: Date.now(),
          })
        }
      }
    }
  }
}
