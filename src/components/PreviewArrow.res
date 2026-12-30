external makeStyle: {..} => ReactDOM.Style.t = "%identity"

module Logic = {
  let calculateNavParams = (hotspot: Types.hotspot) => PreviewArrowNav.calculateNavParams(hotspot)
}

@react.component
let make = (
  ~sceneIndex: int,
  ~hotspotIndex: int,
  ~dispatch: Actions.action => unit,
  ~elementId: string,
  ~isTargetAutoForward as initialAF: bool,
  ~sequenceLabel: option<int>,
  ~isReturnNode: bool,
  ~scenes as _scenes: array<Types.scene>,
  ~state as _stateProp: Types.state,
  ~isDrawerOpen=false,
  ~onDrawerEnter=?,
) => {
  let state = AppContext.useAppState()
  // 1. Local state for instant feedback & animations
  let (localIsAF, setLocalIsAF) = React.useState(_ => initialAF)
  let (flickerRed, setFlickerRed) = React.useState(_ => false)
  let (flickerYellow, setFlickerYellow) = React.useState(_ => false)
  let (isSwapping, setIsSwapping) = React.useState(_ => false)
  let (flickerMove, setFlickerMove) = React.useState(_ => false)
  let (isDeleteCollapsing, setIsDeleteCollapsing) = React.useState(_ => false)
  let (isDeleting, setIsDeleting) = React.useState(_ => false)
  let toggleInFlightRef = React.useRef(false)
  /* A press on the marker is a click only when it stays put and short. The
  control gets pointerdown but never pointerup or click: the marker is
  repositioned as the camera moves, so the release lands on whatever replaced
  it under the pointer and the browser fires the click on an ancestor instead.
  Capturing the pointer on the control keeps the release here, and the press is
  then split by distance and time: a click opens the hotspot menu, a drag
  belongs to the camera. */
  let pressRef = React.useRef(None)
  let swallowClickRef = React.useRef(false)
  /* Known and parked: a drag that starts on a marker does not pan the camera.
  The marker layer is an overlay over the panorama, so pannellum never sees the
  mousedown, and handing it over is not a small fix - a synthetic mousedown plus
  synthetic moves was measured to start no drag at all, whether the moves were
  dispatched on the document, the window or the panorama container itself
  (activeYaw stayed 0 in all three). Making a marker drag pan means giving the
  press to the panorama for real, i.e. restructuring the marker's hit area so
  the press lands on the panorama and the marker only claims the release inside
  the click threshold. What is fixed here is the other half: the click reaches
  the control at all, and a press that travels no longer navigates. */
  let isMovingThis = switch state.movingHotspot {
  | Some(mh) => mh.sceneIndex == sceneIndex && mh.hotspotIndex == hotspotIndex
  | None => false
  }
  let showToggleAnimationState = flickerYellow || isSwapping
  let showDeleteAnimationState = flickerRed
  let suppressDrawerOpen = isDeleteCollapsing || isDeleting
  let effectiveDrawerOpen = if suppressDrawerOpen {
    false
  } else {
    isDrawerOpen || showToggleAnimationState || showDeleteAnimationState
  }
  let secondaryCollapseClass = if isDeleteCollapsing || isDeleting {
    "!opacity-0 !translate-x-0 !translate-y-0 pointer-events-none"
  } else {
    ""
  }

  // Detect completion of move to trigger blink
  let prevIsMovingThis = React.useRef(false)
  React.useEffect1(() => {
    if prevIsMovingThis.current && !isMovingThis {
      // Move was just committed or cancelled
      // We only want to blink if it was committed, but for now let's blink anyway
      setFlickerMove(_ => true)
      let _ = setTimeout(() => setFlickerMove(_ => false), 800)
    }
    prevIsMovingThis.current = isMovingThis
    None
  }, [isMovingThis])

  // 2. Button Swap Logic (Uses localIsAF for instant feedback)
  let centerContent = if isMovingThis {
    <LucideIcons.Move.make className="text-white" size=20 strokeWidth={3.0} />
  } else if isReturnNode {
    <span className="hs-hotspot-face-text is-return"> {React.string("R")} </span>
  } else if showToggleAnimationState {
    if localIsAF {
      <LucideIcons.ChevronsRight.make className="text-white" size=20 strokeWidth={3.0} />
    } else {
      <LucideIcons.ChevronUp.make className="text-white" size=20 strokeWidth={3.0} />
    }
  } else {
    switch sequenceLabel {
    | Some(sequenceNo) =>
      <span className="hs-hotspot-face-text"> {React.string(Int.toString(sequenceNo))} </span>
    | None =>
      if localIsAF {
        <LucideIcons.ChevronsRight.make className="text-white" size=20 strokeWidth={3.0} />
      } else {
        <LucideIcons.ChevronUp.make className="text-white" size=20 strokeWidth={3.0} />
      }
    }
  }

  let rightIcon = if isMovingThis {
    <LucideIcons.ChevronUp.make className="text-white" size=18 strokeWidth={3.0} />
  } else if localIsAF {
    <LucideIcons.ChevronUp.make className="text-white" size=18 strokeWidth={3.0} />
  } else {
    <LucideIcons.ChevronsRight.make className="text-white" size=18 strokeWidth={3.0} />
  }

  React.useEffect1(() => {
    // Only sync from external state if we are not actively toggling locally
    if !toggleInFlightRef.current {
      let currentState = AppContext.getBridgeState()
      let activeScenesForSync = SceneInventory.getActiveScenes(
        currentState.inventory,
        currentState.sceneOrder,
      )
      let nextIsAF = switch Belt.Array.get(activeScenesForSync, sceneIndex) {
      | Some(scene) =>
        switch Belt.Array.get(scene.hotspots, hotspotIndex) {
        | Some(hotspot) =>
          switch hotspot.isAutoForward {
          | Some(b) => b
          | None => false
          }
        | None => localIsAF
        }
      | None => localIsAF
      }
      setLocalIsAF(_ => nextIsAF)
    }
    None
  }, [state.structuralRevision])

  let centerStateClass = if isMovingThis {
    "is-moving"
  } else if localIsAF {
    "is-autoforward"
  } else {
    "is-manual"
  }

  let rightStateClass = if !localIsAF {
    "is-autoforward-target"
  } else {
    "is-manual-target"
  }

  let centerSwapClass = if isSwapping {
    "hs-hotspot-swap-center-out"
  } else {
    ""
  }
  let toggleSwapClass = if isSwapping {
    "hs-hotspot-swap-toggle-in"
  } else {
    ""
  }
  let keepDrawerOpen = () =>
    switch onDrawerEnter {
    | Some(fn) => fn()
    | None => ()
    }

  /* The hotspot menu belongs to editing. In preview and simulation a click on a
  marker is navigation, which is handled by the layer above this control - so
  outside editing the press must leave the click alone. */
  let isEditing = switch state.appMode {
  | Interactive({uiMode}) =>
    switch uiMode {
    | Simulation(_) | Teaser => false
    | Viewing | EditingHotspots | EditingMetadata(_) => true
    }
  | Initializing | SystemBlocking(_) => false
  }

  let openHotspotMenu = anchor => {
    let activeScenes = SceneInventory.getActiveScenes(state.inventory, state.sceneOrder)
    switch Belt.Array.get(activeScenes, sceneIndex) {
    | Some(scene) =>
      switch Belt.Array.get(scene.hotspots, hotspotIndex) {
      | Some(hotspot) =>
        EventBus.dispatch(
          EventBus.OpenHotspotMenu({"anchor": anchor, "hotspot": hotspot, "index": hotspotIndex}),
        )
      | None => ()
      }
    | None => ()
    }
  }

  <div
    id=elementId
    className={`absolute top-0 left-0 z-[6000] ${isMovingThis
        ? "pointer-events-none"
        : "group pointer-events-auto"} ${effectiveDrawerOpen
        ? "hs-hotspot-drawer-open"
        : ""} ${isDeleting
        ? "opacity-0 scale-[0.72]"
        : "opacity-100 scale-100"} origin-center transition-all duration-300 ease-[cubic-bezier(0.34,1.56,0.64,1)] -translate-x-1/2 -translate-y-1/2`}
    style={makeStyle({
      "--sweep-duration": localIsAF ? "1.5s" : "4s",
    })}
  >
    <div
      className={`relative flex items-center justify-center w-8 h-8 ${isMovingThis
          ? "pointer-events-none"
          : ""}`}
    >
      // CENTER BUTTON
      <div
        className={`hs-hotspot-control hs-hotspot-control--center absolute inset-0 rounded-md flex items-center justify-center z-20 overflow-hidden ${centerStateClass} ${centerSwapClass} ${flickerMove
            ? "animate-flicker-yellow-flat"
            : ""} ${isDeleteCollapsing || isDeleting || isMovingThis
            ? "pointer-events-none"
            : "cursor-pointer"}`}
        onPointerDown={e => {
          let el = ReactEvent.Pointer.currentTarget(e)
          let _ = %raw(`function(el, ev){ try { el.setPointerCapture(ev.pointerId); } catch (_) {} }`)(
            el,
            ReactEvent.Pointer.nativeEvent(e),
          )
          pressRef.current = Some({
            "x": Belt.Int.toFloat(ReactEvent.Pointer.clientX(e)),
            "y": Belt.Int.toFloat(ReactEvent.Pointer.clientY(e)),
            "t": Date.now(),
          })
          swallowClickRef.current = false
        }}
        onPointerUp={e => {
          let el = ReactEvent.Pointer.currentTarget(e)
          let _ = %raw(`function(el, ev){ try { el.releasePointerCapture(ev.pointerId); } catch (_) {} }`)(
            el,
            ReactEvent.Pointer.nativeEvent(e),
          )
          switch pressRef.current {
          | Some(press) =>
            pressRef.current = None
            let dx = Math.abs(Belt.Int.toFloat(ReactEvent.Pointer.clientX(e)) -. press["x"])
            let dy = Math.abs(Belt.Int.toFloat(ReactEvent.Pointer.clientY(e)) -. press["y"])
            if !isEditing {
              /* Navigation is the layer above; do not swallow its click. */
              ()
            } else if dx < 5.0 && dy < 5.0 && Date.now() -. press["t"] < 500.0 {
              /* The click may still arrive; it must not also navigate. */
              swallowClickRef.current = true
              let _ = ReBindings.Window.setTimeout(() => {
                swallowClickRef.current = false
              }, 600)
              openHotspotMenu(Obj.magic(el))
            } else {
              /* A press that travelled is a camera gesture, or an attempt at
              one: it must not also act as a click on the hotspot. */
              swallowClickRef.current = true
              let _ = ReBindings.Window.setTimeout(() => {
                swallowClickRef.current = false
              }, 600)
            }
          | None => ()
          }
        }}
        onClick={e =>
          if state.isLinking {
            /* In link mode a click on a marker is neither a placement nor
            navigation: it opens that marker's own menu and leaves the mode
            running. Navigating from here ended link mode (SetActiveScene
            resets it), so a stray click cost the user the mode they were in. */
            e->JsxEvent.Mouse.stopPropagation
            /* The press that opened this menu is not a placement: drop any
               waypoint the stage press started, so the menu is the only thing
               pending and the next Escape leaves the mode rather than
               cancelling a waypoint nobody asked for. */
            dispatch(ClearLinkDraft)
            openHotspotMenu(Obj.magic(ReactEvent.Mouse.currentTarget(e)))
          } else if swallowClickRef.current {
            swallowClickRef.current = false
            e->JsxEvent.Mouse.stopPropagation
          } else {
            PreviewArrowSupport.handleMainClick(
              e,
              ~sceneIndex,
              ~hotspotIndex,
              ~dispatch,
              ~isMovingThis,
            )
          }}
      >
        {!isMovingThis
          ? <div
              className="absolute inset-0 bg-gradient-to-b from-transparent via-white/25 to-transparent pointer-events-none animate-diagonal-sweep scale-[2]"
            />
          : React.null}
        {centerContent}
      </div>

      {!isMovingThis
        ? <>
            // RIGHT BUTTON (Toggle)
            <div
              className={`hs-hotspot-control hs-hotspot-control--secondary hs-hotspot-control--toggle absolute inset-0 rounded-md flex items-center justify-center z-10 cursor-pointer 
                         transition-all duration-300 ease-out 
                         opacity-0 translate-x-0
                         group-hover:opacity-100 group-hover:translate-x-[108%]
                         ${rightStateClass} ${flickerYellow
                  ? "animate-flicker-yellow"
                  : ""} ${toggleSwapClass} ${secondaryCollapseClass}`}
              onMouseEnter={_ => keepDrawerOpen()}
              onClick={e =>
                PreviewArrowSupport.handleRightClick(
                  e,
                  ~sceneIndex,
                  ~hotspotIndex,
                  ~localIsAF,
                  ~toggleInFlightRef,
                  ~setFlickerYellow,
                  ~setIsSwapping,
                  ~setLocalIsAF,
                  ~dispatch,
                )}
            >
              {rightIcon}
            </div>
            // BOTTOM BUTTON (Move)
            <div
              className={`hs-hotspot-control hs-hotspot-control--secondary hs-hotspot-control--move absolute inset-0 rounded-md flex items-center justify-center z-10 cursor-pointer 
                         transition-all duration-300 ease-out 
                         opacity-0 translate-y-0
                         group-hover:opacity-100 group-hover:translate-y-[108%] ${isMovingThis
                  ? "is-moving"
                  : ""} ${secondaryCollapseClass}`}
              onMouseEnter={_ => keepDrawerOpen()}
              onClick={e =>
                PreviewArrowSupport.handleMoveClick(e, ~sceneIndex, ~hotspotIndex, ~dispatch)}
              title={isMovingThis ? "Cancel Move" : "Move Hotspot"}
            >
              {isMovingThis
                ? <LucideIcons.X.make className="text-white" size={14} strokeWidth={3.0} />
                : <LucideIcons.Move.make className="text-white" size={14} strokeWidth={3.0} />}
            </div>
            // RETARGET BUTTON (#)
            <div
              className={`hs-hotspot-control hs-hotspot-control--secondary hs-hotspot-control--retarget absolute inset-0 rounded-md flex items-center justify-center z-10 cursor-pointer 
                         transition-all duration-300 ease-out 
                         opacity-0 translate-y-0
                         group-hover:opacity-100 group-hover:translate-y-[216%] ${secondaryCollapseClass}`}
              onMouseEnter={_ => keepDrawerOpen()}
              onClick={e => PreviewArrowSupport.handleRetargetClick(e, ~sceneIndex, ~hotspotIndex)}
              title="Change Target Scene"
            >
              <span className="text-white font-black text-[16px] leading-none mb-0.5">
                {React.string("#")}
              </span>
            </div>
            // LEFT BUTTON (Delete)
            <button
              type_="button"
              ariaLabel="Delete Hotspot"
              className={`hs-hotspot-control hs-hotspot-control--secondary hs-hotspot-control--delete absolute inset-0 rounded-md flex items-center justify-center z-10 cursor-pointer
                         transition-all duration-300 ease-out 
                         opacity-0 translate-x-0
                         group-hover:opacity-100 group-hover:translate-x-[-108%]
                         ${flickerRed ? "animate-flicker-red" : ""} ${secondaryCollapseClass}`}
              onMouseEnter={_ => keepDrawerOpen()}
              onClick={e =>
                PreviewArrowSupport.handleDeleteClick(
                  e,
                  ~sceneIndex,
                  ~hotspotIndex,
                  ~dispatch,
                  ~setFlickerRed,
                  ~setIsDeleteCollapsing,
                  ~setIsDeleting,
                )}
              title="Delete Hotspot"
            >
              <LucideIcons.Trash2.make className="text-white" size=14 strokeWidth=3.0 />
            </button>
          </>
        : React.null}
    </div>
  </div>
}
