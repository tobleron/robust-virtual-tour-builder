/* src/systems/Scene/SceneTransition.res */

open ReBindings
open Types
open Actions

type viewport = ViewerSystem.Pool.viewport

type getStateFn = unit => state

let swapFinalizeRetryMs = 50
let maxSwapFinalizeAttempts = 200

let syncSceneCoupledState = (~viewer, ~state, ~dispatch) => {
  SceneTransitionSupport.syncSceneCoupledState(~viewer, ~state, ~dispatch)
}

let completeSwapTransition = (~getState, ~loadedScene: scene, ~dispatch) => {
  SceneTransitionSupport.completeSwapTransition(~getState, ~loadedScene, ~dispatch)
}

let completeSupervisorTask = (~taskId: option<string>=?) => {
  switch taskId {
  | Some(tid) => NavigationSupervisor.complete(tid)
  | None => ()
  }
}

let rec finalizeSwap = (
  ~getState,
  ~dispatch,
  ~loadedScene: scene,
  ~taskId: option<string>=?,
  ~attempt=0,
) => {
  let shouldFinalize = switch taskId {
  | Some(tid) => NavigationSupervisor.isCurrentTaskId(tid)
  | None => true
  }

  if shouldFinalize {
    switch ViewerSystem.getActiveViewerReadyForScene(loadedScene.id) {
    | Some(v) =>
      let currentState: state = getState()
      syncSceneCoupledState(~viewer=v, ~state=currentState, ~dispatch)
      EventBus.dispatch(ForceHotspotSync)
      HotspotLine.updateLines(
        v,
        currentState,
        ~mouseEvent=?ViewerState.state.contents.lastMouseEvent->Nullable.toOption,
        (),
      )
      completeSwapTransition(~getState, ~loadedScene, ~dispatch)
      completeSupervisorTask(~taskId?)
    | None =>
      if attempt < maxSwapFinalizeAttempts {
        let _ = Window.setTimeout(
          () => finalizeSwap(~getState, ~dispatch, ~loadedScene, ~taskId?, ~attempt=attempt + 1),
          swapFinalizeRetryMs,
        )
      } else {
        Logger.error(
          ~module_="SceneTransition",
          ~message="SWAP_FINALIZE_TIMEOUT",
          ~data=Some({"sceneId": loadedScene.id, "attempts": attempt}),
          (),
        )
        // Fail closed: recover FSM/task but do not emit SimulationAdvanceComplete.
        dispatch(DispatchNavigationFsmEvent(StabilizeComplete))
        completeSupervisorTask(~taskId?)
      }
    }
  }
}

@set external setPannellumViewerOnWindow: ({..}, ReBindings.Viewer.t) => unit = "pannellumViewer"
let assignGlobalViewer = nv => setPannellumViewerOnWindow(Window.window, nv)

let clearHotspotLines = () => {
  Dom.getElementById("viewer-hotspot-lines")
  ->Nullable.toOption
  ->Option.forEach(svg => Dom.setTextContent(svg, ""))
}

let updateGlobalStateAndViewer = (
  ~getState,
  ~dispatch,
  ~loadedScene: scene,
  nv,
  ~taskId: option<string>=?,
) => {
  ViewerSystem.Pool.swapActive()
  ViewerSystem.Pool.getActive()->Option.forEach(v => ViewerSystem.Pool.clearCleanupTimeout(v.id))

  assignGlobalViewer(nv)
  clearHotspotLines()

  let _ = Window.setTimeout(() => finalizeSwap(~getState, ~dispatch, ~loadedScene, ~taskId?), 50)
}

let updateDomTransitions = (~transition: transition, ~isSimulationActive: bool, av, iv) => {
  SceneTransitionSupport.updateDomTransitions(~transition, ~isSimulationActive, av, iv)
}

let cleanupViewerInstance = (ov, vp: viewport, ~taskId: option<string>=?) => {
  let sceneId = switch taskId {
  | Some(_tid) =>
    NavigationSupervisor.getCurrentTask()
    ->Option.map(t => t.targetSceneId)
    ->Option.getOr("unknown")
  | None => "unknown"
  }

  switch taskId {
  | Some(tid) => NavigationSupervisor.transitionTo(tid, Stabilizing(tid, sceneId))
  | None => ()
  }

  // Decoupled completion lifecycle:
  // Task completes via finalizeSwap (~50ms), but resource cleanup happens here (~500ms).
  // Cancellation is handled by ViewerPool via clearCleanupTimeout.
  let resourceCleanupId = Window.setTimeout(() => {
    /* This timer outlives the swap that armed it. By the time it fires the
       container may already hold the next project's viewer, and destroying
       "whatever is there now" left a loaded project with no viewer at all.
       Only tear down the instance this cleanup was armed for. */
    ov->Nullable.toOption->Option.forEach(oldInstance => {
      /* Superseded: a different viewer now owns this container, so this one is
         no longer the one on screen and must be left alone. */
      let superseded = switch ViewerSystem.Pool.getInstanceForContainer(vp.containerId) {
      | Some(current) => current !== oldInstance
      | None => false
      }
      /* Never destroy the instance the pool currently treats as active: after
         a project load the roles have moved on and this timer would otherwise
         tear down the viewer the user is looking at. */
      let isActive = switch ViewerSystem.Pool.getActive() {
      | Some(entry) => switch entry.instance {
        | Some(instance) => instance === oldInstance
        | None => false
        }
      | None => false
      }
      if !superseded && !isActive {
        ViewerSystem.Adapter.destroy(oldInstance)
        ViewerSystem.Pool.clearInstance(vp.containerId)
      }
    })
    ViewerSystem.Pool.clearCleanupTimeout(vp.id)
  }, 500)

  // Register the resource cleanup task so it can be cancelled
  ViewerSystem.Pool.setCleanupTimeout(vp.id, Some(resourceCleanupId))
}

let cleanupSnapshotOverlay = () => {
  Dom.getElementById("viewer-snapshot-overlay")
  ->Nullable.toOption
  ->Option.forEach(s => {
    Dom.remove(s, "snapshot-visible")
    let _ = Window.setTimeout(() => {
      if !(Dom.classList(s)->Dom.ClassList.contains("snapshot-visible")) {
        Dom.setBackgroundImage(s, "none")
      }
    }, 450)
  })
}

let scheduleCleanup = (ov, ~taskId: option<string>=?) => {
  let clv = ViewerSystem.Pool.getInactive()
  switch clv {
  | Some(vp) => cleanupViewerInstance(ov, vp, ~taskId?)
  | None => ()
  }
  cleanupSnapshotOverlay()
}

let maxSwapRetries = 3
/* A spare that is still loading is not a bad spare. This is the budget the
swap waits for one before refusing it, and it matches the finalize wait. */
let maxSpareReadyRetries = 200
/* The retry count alone was the only bound, and 200 retries of 50ms*(n+1) adds up
   to 50 * (1+2+...+200) = 1,005,000 ms: a stuck swap left the navigation FSM in
   Stabilizing for about seventeen minutes, which on screen is a frozen app rather
   than a slow one. A person needs the fail-closed recovery - notification,
   StabilizeComplete, back to Idle with the room still clickable - while they are
   still looking. Ten seconds leaves a slow-but-working spare room to arrive and
   puts the recovery on screen. The count stays as a secondary limit. */
let swapRetryBudgetMs = 10000
let noInactiveViewerWarnCooldownMs = 5000.0
let lastNoInactiveViewerWarnAt = ref(0.0)

let logNoInactiveViewerFallback = () => {
  SceneTransitionSupport.logNoInactiveViewerFallback(
    ~lastNoInactiveViewerWarnAt,
    ~cooldownMs=noInactiveViewerWarnCooldownMs,
  )
}

let performSwap = (
  loadedScene: scene,
  _loadStartTime,
  ~taskId: option<string>=?,
  ~getState: getStateFn,
  ~dispatch,
  ~transition,
) => {
  let swapRetryStartMs = Date.now()
  let rec attemptSwap = (~retryCount: int) => {
    Logger.debug(
      ~module_="SceneTransition",
      ~message="PERFORM_SWAP",
      ~data=Some({"targetScene": loadedScene.name, "attempt": retryCount + 1}),
      (),
    )

    switch taskId {
    | Some(tid) => NavigationSupervisor.transitionTo(tid, Swapping(tid, loadedScene.id))
    | None => ()
    }

    let (av, iv) = (ViewerSystem.Pool.getActive(), ViewerSystem.Pool.getInactive())
    let (ov, nv) = (ViewerSystem.getActiveViewer(), ViewerSystem.getInactiveViewer())
    let isActiveViewerTarget = switch Nullable.toOption(ov) {
    | Some(v) => ViewerSystem.isViewerReadyForScene(v, loadedScene.id)
    | None => false
    }

    /* If the active viewer is already showing the target scene there is nothing
       to swap: the scene arrived in the layer that is on screen, which happens
       when a project is opened and the first scene is loaded into the active
       viewport rather than the spare one. Waiting for an inactive viewer in
       that case can only end in the finalize timeout. */
    let firstLoad = isActiveViewerTarget

    if firstLoad {
      Logger.debug(~module_="SceneTransition", ~message="INITIAL_SWAP_NO_INACTIVE", ())
      ViewerSystem.getActiveViewer()
      ->Nullable.toOption
      ->Option.forEach(assignGlobalViewer)
      finalizeSwap(~getState, ~dispatch, ~loadedScene, ~taskId?)
    } else {
      switch Nullable.toOption(nv) {
      | Some(newViewer)
        if ViewerSystem.isViewerShowingScene(newViewer, loadedScene.id) =>
        Logger.debug(~module_="SceneTransition", ~message="SWAPPING_VIEWERS", ())
        updateGlobalStateAndViewer(~getState, ~dispatch, ~loadedScene, newViewer, ~taskId?)
        let isSimulationActive = getState().simulation.status == Running
        updateDomTransitions(~transition, ~isSimulationActive, av, iv)
        scheduleCleanup(ov, ~taskId?)
      | Some(_) | None =>
        /* The spare layer is not showing the scene we just loaded. Swapping onto
        it would put an empty panorama on screen and leave the tour blank, which
        is exactly what an import did before this guard: two loads had run into
        one container and the spare was empty. Retry while there is time, and if
        it never becomes ready, keep the working layer on screen and say so. */
        /* The spare is not ready yet, and a load takes longer than the swap
        retry budget: wait for it to settle before deciding the layer is bad. */
        if retryCount < maxSpareReadyRetries && Belt.Float.toInt(Date.now() -. swapRetryStartMs) < swapRetryBudgetMs {
          Logger.debug(
            ~module_="SceneTransition",
            ~message="RETRY_SWAP_BECAUSE_SPARE_NOT_READY",
            ~data=Some({"attempt": retryCount + 1, "scene": loadedScene.id}),
            (),
          )
          let delay = 50 * (retryCount + 1)
          let _ = Window.setTimeout(() => attemptSwap(~retryCount=retryCount + 1), delay)
        } else {
          Logger.error(
            ~module_="SceneTransition",
            ~message="SWAP_REFUSED_SPARE_NOT_READY",
            ~data=Some({"scene": loadedScene.id, "retries": retryCount}),
            (),
          )
          NotificationManager.dispatch({
            id: "",
            importance: Warning,
            context: Operation("scene_transition"),
            message: "This room did not finish loading. The view has been left on the previous room - try reopening the tour.",
            details: None,
            action: None,
            duration: NotificationTypes.defaultTimeoutMs(Warning),
            dismissible: true,
            createdAt: Date.now(),
          })
          logNoInactiveViewerFallback()
          ViewerSystem.getActiveViewer()
          ->Nullable.toOption
          ->Option.forEach(assignGlobalViewer)
          dispatch(SyncSceneNames)
          finalizeSwap(~getState, ~dispatch, ~loadedScene, ~taskId?)
        }
      }
    }
  }

  attemptSwap(~retryCount=0)
}
