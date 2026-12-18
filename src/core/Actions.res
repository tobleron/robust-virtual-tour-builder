// @efficiency-role: data-model
open Types

type rec action =
  | SetPreloadingScene(int)
  | StartLinking(option<linkDraft>)
  | StopLinking
  | UpdateLinkDraft(linkDraft)
  | SetIsTeasing(bool)
  | SetTourName(string)
  | IncrementDiscoveringTitle
  | DecrementDiscoveringTitle
  | AddScenes(array<JSON.t>)
  | SetActiveScene(int, float, float, option<transition>)
  | AddHotspot(int, hotspot)
  | RemoveHotspot(int, int)
  | StartMovingHotspot(int, int)
  | StopMovingHotspot
  | CommitHotspotMove(int, int, float, float)
  | ReorderScenes(int, int)
  | ClearHotspots(int)
  | DeleteScene(int)
  | RemoveDeletedSceneId(string)
  | SyncSceneNames
  | ApplyLazyRename(int, string)
  | UpdateSceneMetadata(int, JSON.t)
  | SetSceneArrivalView(int, float, float, float)
  | ClearSceneArrivalView(int)
  | SetSceneArrivalHfov(int, float)
  | UpdateHotspotMetadata(int, int, JSON.t)
  | UpdateHotspotTargetView(int, int, float, float, float)
  | AddToTimeline(JSON.t)
  | SetTimeline(array<timelineItem>)
  | SetActiveTimelineStep(option<string>)
  | RemoveFromTimeline(string)
  | ReorderTimeline(int, int)
  | UpdateTimelineStep(string, JSON.t)
  | LoadProject(JSON.t)
  | RestoreState(state)
  | Reset
  | SetSimulationMode(bool)
  | SetNavigationStatus(navigationStatus)
  | SetIncomingLink(option<linkInfo>)
  | ResetAutoForwardChain
  | AddToAutoForwardChain(int)
  | IncrementJourneyId
  | SetCurrentJourneyId(int)
  | NavigationCompleted(journeyData)
  | SetExifReport(JSON.t)
  // Simulation Actions
  | StartAutoPilot(int, bool) // journeyId, skipAutoForward
  | StopAutoPilot
  | AddVisitedLink(string)
  | ClearVisitedLinks
  | SetStoppingOnArrival(bool)
  | SetSkipAutoForward(bool)
  | UpdateAdvanceTime(float)
  | SetPendingAdvance(option<int>)
  | SetSessionId(string)
  | SetNavigationFsmState(NavigationFSM.distinctState)
  | DispatchNavigationFsmEvent(NavigationFSM.event)
  | DispatchAppFsmEvent(AppFSM.event)
  | SetLogo(option<file>)
  | SetMarketingSettings(string, string, string, bool, bool)
  | SetTripodDeadZoneEnabled(bool)
  | Batch(array<action>)
  | PatchSceneThumbnail(string, file) // sceneId, newTinyFile
  | CleanupTimeline // Remove duplicate/orphaned timeline items
  | MarkSceneVisited(string)

let sceneActionToString = (action: action): option<string> =>
  switch action {
  | AddScenes(arr) => Some(`AddScenes(${Belt.Int.toString(Belt.Array.length(arr))})`)
  | SetActiveScene(idx, _, _, _) => Some(`SetActiveScene(${Belt.Int.toString(idx)})`)
  | ReorderScenes(i1, i2) =>
    Some(`ReorderScenes(${Belt.Int.toString(i1)}, ${Belt.Int.toString(i2)})`)
  | DeleteScene(idx) => Some(`DeleteScene(${Belt.Int.toString(idx)})`)
  | RemoveDeletedSceneId(id) => Some(`RemoveDeletedSceneId(${id})`)
  | SyncSceneNames => Some("SyncSceneNames")
  | ApplyLazyRename(idx, name) => Some(`ApplyLazyRename(${Belt.Int.toString(idx)}, ${name})`)
  | UpdateSceneMetadata(idx, _) => Some(`UpdateSceneMetadata(${Belt.Int.toString(idx)})`)
  | SetSceneArrivalView(idx, _, _, _) => Some(`SetSceneArrivalView(${Belt.Int.toString(idx)})`)
  | SetSceneArrivalHfov(idx, _) => Some(`SetSceneArrivalHfov(${Belt.Int.toString(idx)})`)
  | ClearSceneArrivalView(idx) => Some(`ClearSceneArrivalView(${Belt.Int.toString(idx)})`)
  | _ => None
  }

let hotspotActionToString = (action: action): option<string> =>
  switch action {
  | AddHotspot(idx, _) => Some(`AddHotspot(${Belt.Int.toString(idx)})`)
  | RemoveHotspot(sIdx, hIdx) =>
    Some(`RemoveHotspot(${Belt.Int.toString(sIdx)}, ${Belt.Int.toString(hIdx)})`)
  | StartMovingHotspot(sIdx, hIdx) =>
    Some(`StartMovingHotspot(${Belt.Int.toString(sIdx)}, ${Belt.Int.toString(hIdx)})`)
  | StopMovingHotspot => Some("StopMovingHotspot")
  | CommitHotspotMove(sIdx, hIdx, _, _) =>
    Some(`CommitHotspotMove(${Belt.Int.toString(sIdx)}, ${Belt.Int.toString(hIdx)})`)
  | ClearHotspots(idx) => Some(`ClearHotspots(${Belt.Int.toString(idx)})`)
  | UpdateHotspotMetadata(sIdx, hIdx, _) =>
    Some(`UpdateHotspotMetadata(${Belt.Int.toString(sIdx)}, ${Belt.Int.toString(hIdx)})`)
  | UpdateHotspotTargetView(sIdx, hIdx, _, _, _) =>
    Some(`UpdateHotspotTargetView(${Belt.Int.toString(sIdx)}, ${Belt.Int.toString(hIdx)})`)
  | _ => None
  }

let timelineActionToString = (action: action): option<string> =>
  switch action {
  | AddToTimeline(_) => Some("AddToTimeline")
  | SetTimeline(_) => Some("SetTimeline")
  | SetActiveTimelineStep(opt) => Some(`SetActiveTimelineStep(${opt->Option.getOr("None")})`)
  | RemoveFromTimeline(id) => Some(`RemoveFromTimeline(${id})`)
  | ReorderTimeline(i1, i2) =>
    Some(`ReorderTimeline(${Belt.Int.toString(i1)}, ${Belt.Int.toString(i2)})`)
  | UpdateTimelineStep(id, _) => Some(`UpdateTimelineStep(${id})`)
  | _ => None
  }

let navigationActionToString = (action: action): option<string> =>
  switch action {
  | SetNavigationStatus(_) => Some("SetNavigationStatus")
  | SetIncomingLink(_) => Some("SetIncomingLink")
  | ResetAutoForwardChain => Some("ResetAutoForwardChain")
  | AddToAutoForwardChain(idx) => Some(`AddToAutoForwardChain(${Belt.Int.toString(idx)})`)
  | IncrementJourneyId => Some("IncrementJourneyId")
  | SetCurrentJourneyId(id) => Some(`SetCurrentJourneyId(${Belt.Int.toString(id)})`)
  | NavigationCompleted(_) => Some("NavigationCompleted")
  | SetNavigationFsmState(state) => Some(`SetNavigationFsmState(${NavigationFSM.toString(state)})`)
  | DispatchNavigationFsmEvent(_) => Some(`DispatchNavigationFsmEvent`)
  | _ => None
  }

let simulationActionToString = (action: action): option<string> =>
  switch action {
  | SetSimulationMode(b) => Some(`SetSimulationMode(${b ? "true" : "false"})`)
  | StartAutoPilot(_, _) => Some("StartAutoPilot")
  | StopAutoPilot => Some("StopAutoPilot")
  | AddVisitedLink(linkId) => Some(`AddVisitedLink(${linkId})`)
  | ClearVisitedLinks => Some("ClearVisitedLinks")
  | SetStoppingOnArrival(_) => Some("SetStoppingOnArrival")
  | SetSkipAutoForward(_) => Some("SetSkipAutoForward")
  | UpdateAdvanceTime(_) => Some("UpdateAdvanceTime")
  | SetPendingAdvance(_) => Some("SetPendingAdvance")
  | _ => None
  }

let uiActionToString = (action: action): option<string> =>
  switch action {
  | SetPreloadingScene(idx) => Some(`SetPreloadingScene(${Belt.Int.toString(idx)})`)
  | StartLinking(_) => Some("StartLinking")
  | StopLinking => Some("StopLinking")
  | UpdateLinkDraft(_) => Some("UpdateLinkDraft")
  | SetIsTeasing(b) => Some(`SetIsTeasing(${b ? "true" : "false"})`)
  | SetTourName(name) => Some(`SetTourName(${name})`)
  | LoadProject(_) => Some("LoadProject")
  | RestoreState(_) => Some("RestoreState")
  | Reset => Some("Reset")
  | SetExifReport(_) => Some("SetExifReport")
  | SetSessionId(id) => Some(`SetSessionId(${id})`)
  | SetLogo(_) => Some("SetLogo")
  | SetMarketingSettings(_, _, _, _, _) => Some("SetMarketingSettings")
  | SetTripodDeadZoneEnabled(_) => Some("SetTripodDeadZoneEnabled")
  | DispatchAppFsmEvent(_) => Some("DispatchAppFsmEvent")
  | CleanupTimeline => Some("CleanupTimeline")
  | _ => None
  }

let rec actionToString = (action: action): string => {
  switch action {
  | Batch(actions) =>
    "Batch([" ++ actions->Belt.Array.map(actionToString)->Belt.Array.joinWith(", ", x => x) ++ "])"
  | _ =>
    switch sceneActionToString(action) {
    | Some(s) => s
    | None =>
      switch hotspotActionToString(action) {
      | Some(s) => s
      | None =>
        switch timelineActionToString(action) {
        | Some(s) => s
        | None =>
          switch navigationActionToString(action) {
          | Some(s) => s
          | None =>
            switch simulationActionToString(action) {
            | Some(s) => s
            | None =>
              switch uiActionToString(action) {
              | Some(s) => s
              | None => "UnknownAction"
              }
            }
          }
        }
      }
    }
  }
}
