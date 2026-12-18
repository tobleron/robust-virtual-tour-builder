/* src/core/ReducerModules.res - Reducer Sub-modules */

open Types
open Actions

module Helpers = {
  let updateInteractive = (state: state, updater: interactiveState => interactiveState): state => {
    switch state.appMode {
    | Interactive(s) => {...state, appMode: Interactive(updater(s))}
    | _ => state
    }
  }

  let updateUiMode = (state: state, mode: uiMode): state => {
    updateInteractive(state, s => {...s, uiMode: mode})
  }

  let updateNavigation = (state: state, nav: NavigationFSM.distinctState): state => {
    updateInteractive(state, s => {...s, navigation: nav})
  }

  let updateBackgroundTask = (state: state, task: option<backgroundTask>): state => {
    updateInteractive(state, s => {...s, backgroundTask: task})
  }
}

module Scene = {
  let handleAddScenes = (state: state, scenesData): state => {
    SceneMutations.handleAddScenes(state, scenesData)
  }

  let handleDeleteScene = (state: state, index: int): state => {
    SceneMutations.handleDeleteScene(state, index)
  }

  let handleReorderScenes = (state: state, fromIndex: int, toIndex: int): state => {
    SceneMutations.handleReorderScenes(state, fromIndex, toIndex)
  }

  let handleSetActiveScene = (
    state: state,
    index: int,
    yaw: float,
    pitch: float,
    transition: option<transition>,
  ): state => {
    SceneMutations.handleSetActiveScene(state, index, yaw, pitch, transition)
  }

  let handleUpdateSceneMetadata = (state: state, index: int, metaJson): state => {
    SceneMutations.handleUpdateSceneMetadata(state, index, metaJson)
  }

  let handleSetSceneArrivalView = (state: state, index: int, yaw, pitch, hfov): state => {
    SceneMutations.handleSetSceneArrivalView(state, index, yaw, pitch, hfov)
  }

  let handleSetSceneArrivalHfov = (state: state, index: int, hfov: float): state => {
    SceneMutations.handleSetSceneArrivalHfov(state, index, hfov)
  }

  let handleClearSceneArrivalView = (state: state, index: int): state => {
    SceneMutations.handleClearSceneArrivalView(state, index)
  }

  let handleSyncSceneNames = (state: state): state => {
    {...state, inventory: SceneMutations.syncInventoryNames(state.inventory, state.sceneOrder)}
  }

  let handleApplyLazyRename = (state: state, index: int, name: string): state => {
    SceneMutations.handleApplyLazyRename(state, index, name)
  }

  let reduce = (state: state, action: action): option<state> => {
    switch action {
    | AddScenes(scenesData) => Some(handleAddScenes(state, scenesData))
    | DeleteScene(index) => Some(handleDeleteScene(state, index))
    | ReorderScenes(fromIndex, toIndex) => Some(handleReorderScenes(state, fromIndex, toIndex))
    | SetActiveScene(index, yaw, pitch, transition) =>
      Some(handleSetActiveScene(state, index, yaw, pitch, transition))
    | UpdateSceneMetadata(index, metaJson) =>
      Some(handleUpdateSceneMetadata(state, index, metaJson))
    | SetSceneArrivalView(index, yaw, pitch, hfov) =>
      Some(handleSetSceneArrivalView(state, index, yaw, pitch, hfov))
    | ClearSceneArrivalView(index) => Some(handleClearSceneArrivalView(state, index))
    | SetSceneArrivalHfov(index, hfov) => Some(handleSetSceneArrivalHfov(state, index, hfov))
    | SyncSceneNames => Some(handleSyncSceneNames(state))
    | ApplyLazyRename(index, name) => Some(handleApplyLazyRename(state, index, name))
    | PatchSceneThumbnail(id, file) =>
      Some(SceneMutations.handlePatchSceneThumbnail(state, id, file))
    | _ => None
    }
  }
}

module Hotspot = {
  let reduce = (state: state, action: action): option<state> => {
    switch action {
    | AddHotspot(sceneIndex, hotspot) =>
      Some(HotspotHelpers.handleAddHotspot(state, sceneIndex, hotspot))

    | RemoveHotspot(sceneIndex, hotspotIndex) =>
      Some(HotspotHelpers.handleRemoveHotspot(state, sceneIndex, hotspotIndex))

    | StartMovingHotspot(sceneIndex, hotspotIndex) =>
      Some(HotspotHelpers.handleStartMovingHotspot(state, sceneIndex, hotspotIndex))

    | StopMovingHotspot => Some(HotspotHelpers.handleStopMovingHotspot(state))

    | CommitHotspotMove(sceneIndex, hotspotIndex, yaw, pitch) =>
      Some(HotspotHelpers.handleCommitHotspotMove(state, sceneIndex, hotspotIndex, yaw, pitch))

    | ClearHotspots(index) => Some(HotspotHelpers.handleClearHotspots(state, index))

    | UpdateHotspotTargetView(sceneIndex, hotspotIndex, yaw, pitch, hfov) =>
      Some(
        HotspotHelpers.handleUpdateHotspotTargetView(
          state,
          sceneIndex,
          hotspotIndex,
          yaw,
          pitch,
          hfov,
        ),
      )

    | UpdateHotspotMetadata(sceneIndex, hotspotIndex, metadata) =>
      Some(HotspotHelpers.handleUpdateHotspotMetadata(state, sceneIndex, hotspotIndex, metadata))

    | _ => None
    }
  }
}

module Ui = {
  let reduce = (state: state, action: action): option<state> => {
    switch action {
    | SetPreloadingScene(idx) => Some({...state, preloadingSceneIndex: idx})
    | StartLinking(draft) =>
      Some(
        NavSync.syncNavigationFsm({
          ...state,
          isLinking: true,
          linkDraft: draft,
          appMode: AppFSM.transition(state.appMode, StartAuthoring),
        }),
      )
    | StartAutoPilot(_) =>
      Some({
        ...state,
        isLinking: false,
        linkDraft: None,
        // Simulation handles its own appMode transition via handleStartAutoPilot
      })
    | StopLinking =>
      Some(
        NavSync.syncNavigationFsm({
          ...state,
          isLinking: false,
          linkDraft: None,
          appMode: AppFSM.transition(state.appMode, StopAuthoring),
        }),
      )
    | UpdateLinkDraft(draft) => Some({...state, linkDraft: Some(draft)})
    | SetIsTeasing(val) =>
      Some(
        NavSync.syncNavigationFsm({
          ...state,
          isTeasing: val,
          appMode: AppFSM.transition(state.appMode, val ? StartTeasing : StopTeasing),
        }),
      )
    | Actions.MarkSceneVisited(id) => Some(HubScene.markSceneAsAnimated(id, state))
    | Actions.Reset => Some(HubScene.resetVisitedScenes(state))
    | _ => None
    }
  }
}

module AppFsm = {
  // NOTE: DispatchAppFsmEvent is handled exclusively in
  // NavigationProjectReducer.Navigation.handleAppFsmEvent, which owns the canonical
  // AppFSM.transition call + bidirectional nav-state sync. This module is retained
  // for the Reducer.res alias (Reducer.AppFsm) and potential future responsibilities.
  let reduce = (_state: state, _action: action): option<state> => None
}

module Simulation = {
  let reduce = (state: state, action: action): option<state> => {
    switch action {
    | StartAutoPilot(journeyId, skip) =>
      Some(SimulationHelpers.handleStartAutoPilot(state, journeyId, skip))
    | StartLinking(draft) => Some(SimulationHelpers.handleStartLinking(state, draft))
    | StopAutoPilot => Some(SimulationHelpers.handleStopAutoPilot(state))
    | AddVisitedLink(linkId) => Some(SimulationHelpers.handleAddVisitedLink(state, linkId))
    | ClearVisitedLinks =>
      Some({
        ...state,
        simulation: {
          ...state.simulation,
          visitedLinkIds: [],
        },
      })
    | SetStoppingOnArrival(value) =>
      Some({
        ...state,
        simulation: {
          ...state.simulation,
          stoppingOnArrival: value,
        },
      })
    | SetSkipAutoForward(value) =>
      Some({
        ...state,
        simulation: {
          ...state.simulation,
          skipAutoForwardGlobal: value,
        },
      })
    | UpdateAdvanceTime(time) =>
      Some({
        ...state,
        simulation: {
          ...state.simulation,
          lastAdvanceTime: time,
        },
      })
    | SetPendingAdvance(id) =>
      Some({
        ...state,
        simulation: {
          ...state.simulation,
          pendingAdvanceId: id,
        },
      })
    | _ => None
    }
  }
}

module Timeline = {
  let reduce = (state: state, action: action): option<state> => {
    switch action {
    | AddToTimeline(json) =>
      let item = SimHelpers.parseTimelineItem(json)
      Some({...state, timeline: Belt.Array.concat(state.timeline, [item])})

    | SetTimeline(timeline) => Some({...state, timeline})
    | SetActiveTimelineStep(idOpt) => Some({...state, activeTimelineStepId: idOpt})

    | RemoveFromTimeline(id) =>
      Some({...state, timeline: Belt.Array.keep(state.timeline, t => t.id != id)})

    | ReorderTimeline(fromIdx, toIdx) =>
      if fromIdx != toIdx {
        let itemOpt = Belt.Array.get(state.timeline, fromIdx)
        switch itemOpt {
        | Some(item) =>
          let rest = Belt.Array.keepWithIndex(state.timeline, (_, i) => i != fromIdx)
          let newTimeline = UiHelpers.insertAt(rest, toIdx, item)
          Some({...state, timeline: newTimeline})
        | None => Some(state)
        }
      } else {
        Some(state)
      }

    | UpdateTimelineStep(id, dataJson) =>
      Some(SimHelpers.handleUpdateTimelineStep(state, id, dataJson))

    | CleanupTimeline =>
      let (newState, result) = TimelineCleanup.applyCleanup(state)
      Logger.info(
        ~module_="ReducerModules",
        ~message="TIMELINE_CLEANUP",
        ~data=Some(
          Logger.castToJson({
            "before": result.timelineItemsBefore,
            "after": result.timelineItemsAfter,
            "removed": result.removedCount,
          }),
        ),
        (),
      )
      Some(newState)

    | _ => None
    }
  }
}
