/* src/core/Reducer.res - Consolidated Reducers */

open Types
// open Actions -- Removed to prevent shadowing Reset

// Delegate to sub-modules
module Helpers = ReducerModules.Helpers
module Scene = ReducerModules.Scene
module Hotspot = ReducerModules.Hotspot
module Ui = ReducerModules.Ui
module AppFsm = ReducerModules.AppFsm
module Navigation = NavigationProjectReducer.Navigation
module Simulation = ReducerModules.Simulation
module Timeline = ReducerModules.Timeline
module Project = NavigationProjectReducer.Project

let apply = (
  state: state,
  action: Actions.action,
  reducerFn: (state, Actions.action) => option<state>,
): state => {
  switch reducerFn(state, action) {
  | Some(newState) => newState
  | None => state
  }
}

// --- COMPATIBILITY ALIASES ---
module Mod = {
  module Scene = Scene
  module Hotspot = Hotspot
  module Ui = Ui
  module Navigation = Navigation
  module Simulation = Simulation
  module Timeline = Timeline
  module Project = Project
}

let isStructuralMutation = (action: Actions.action): bool => {
  switch action {
  | Actions.SetTourName(_)
  | Actions.AddScenes(_)
  | Actions.AddHotspot(_, _)
  | Actions.RemoveHotspot(_, _)
  | Actions.ReorderScenes(_, _)
  | Actions.ClearHotspots(_)
  | Actions.DeleteScene(_)
  | Actions.RemoveDeletedSceneId(_)
  | Actions.SyncSceneNames
  | Actions.ApplyLazyRename(_, _)
  | Actions.UpdateSceneMetadata(_, _)
  | Actions.UpdateHotspotMetadata(_, _, _)
  | Actions.UpdateHotspotTargetView(_, _, _, _, _)
  | Actions.CommitHotspotMove(_, _, _, _)
  | Actions.AddToTimeline(_)
  | Actions.SetTimeline(_)
  | Actions.RemoveFromTimeline(_)
  | Actions.ReorderTimeline(_, _)
  | Actions.UpdateTimelineStep(_, _)
  | Actions.LoadProject(_)
  | Actions.Reset
  | Actions.SetExifReport(_)
  | Actions.SetLogo(_)
  | Actions.SetMarketingSettings(_, _, _, _, _)
  | Actions.PatchSceneThumbnail(_, _) => true
  | _ => false
  }
}

let maxBatchDepth = 3

let applyUiOnly = (state: state, action: Actions.action): state => state->apply(action, Ui.reduce)
let applySceneOnly = (state: state, action: Actions.action): state =>
  state->apply(action, Scene.reduce)
let applyHotspotOnly = (state: state, action: Actions.action): state =>
  state->apply(action, Hotspot.reduce)
let applyNavigationOnly = (state: state, action: Actions.action): state =>
  state->apply(action, Navigation.reduce)
let applySimulationOnly = (state: state, action: Actions.action): state =>
  state->apply(action, Simulation.reduce)
let applyTimelineOnly = (state: state, action: Actions.action): state =>
  state->apply(action, Timeline.reduce)
let applyProjectOnly = (state: state, action: Actions.action): state =>
  state->apply(action, Project.reduce)
let applyAppFsmThenNavigation = (state: state, action: Actions.action): state =>
  state->apply(action, AppFsm.reduce)->apply(action, Navigation.reduce)
let applyUiThenSimulation = (state: state, action: Actions.action): state =>
  state->apply(action, Ui.reduce)->apply(action, Simulation.reduce)
let applyFullPipeline = (state: state, action: Actions.action): state => {
  state
  ->apply(action, AppFsm.reduce)
  ->apply(action, Scene.reduce)
  ->apply(action, Hotspot.reduce)
  ->apply(action, Ui.reduce)
  ->apply(action, Navigation.reduce)
  ->apply(action, Simulation.reduce)
  ->apply(action, Timeline.reduce)
  ->apply(action, Project.reduce)
}

let applyRoutedPipeline = (state: state, action: Actions.action): state => {
  switch action {
  // DispatchAppFsmEvent is handled by NavigationProjectReducer.Navigation,
  // which owns the canonical AppFSM.transition call and bidirectional
  // navigation-state sync. AppFsm.reduce is intentionally a no-op.
  | Actions.DispatchAppFsmEvent(_) => applyNavigationOnly(state, action)

  | Actions.AddScenes(_)
  | Actions.SetActiveScene(_, _, _, _)
  | Actions.UpdateViewMirror(_, _)
  | Actions.ReorderScenes(_, _)
  | Actions.DeleteScene(_)
  | Actions.SyncSceneNames
  | Actions.ApplyLazyRename(_, _)
  | Actions.UpdateSceneMetadata(_, _)
  | Actions.PatchSceneThumbnail(_, _) =>
    applySceneOnly(state, action)

  | Actions.AddHotspot(_, _)
  | Actions.RemoveHotspot(_, _)
  | Actions.StartMovingHotspot(_, _)
  | Actions.StopMovingHotspot
  | Actions.CommitHotspotMove(_, _, _, _)
  | Actions.ClearHotspots(_)
  | Actions.UpdateHotspotMetadata(_, _, _)
  | Actions.UpdateHotspotTargetView(_, _, _, _, _) =>
    applyHotspotOnly(state, action)

  | Actions.SetPreloadingScene(_)
  | Actions.StopLinking
  | Actions.UpdateLinkDraft(_)
  | Actions.SetIsTeasing(_)
  | Actions.MarkSceneVisited(_) =>
    applyUiOnly(state, action)

  | Actions.StartLinking(_)
  | Actions.StartAutoPilot(_, _) =>
    applyUiThenSimulation(state, action)

  | Actions.StopAutoPilot
  | Actions.AddVisitedLink(_)
  | Actions.ClearVisitedLinks
  | Actions.SetStoppingOnArrival(_)
  | Actions.SetSkipAutoForward(_)
  | Actions.UpdateAdvanceTime(_)
  | Actions.SetPendingAdvance(_) =>
    applySimulationOnly(state, action)

  | Actions.SetSimulationMode(_)
  | Actions.SetNavigationStatus(_)
  | Actions.SetIncomingLink(_)
  | Actions.ResetAutoForwardChain
  | Actions.AddToAutoForwardChain(_)
  | Actions.IncrementJourneyId
  | Actions.SetCurrentJourneyId(_)
  | Actions.NavigationCompleted(_)
  | Actions.SetNavigationFsmState(_)
  | Actions.DispatchNavigationFsmEvent(_) =>
    applyNavigationOnly(state, action)

  | Actions.AddToTimeline(_)
  | Actions.SetTimeline(_)
  | Actions.SetActiveTimelineStep(_)
  | Actions.RemoveFromTimeline(_)
  | Actions.ReorderTimeline(_, _)
  | Actions.UpdateTimelineStep(_, _)
  | Actions.CleanupTimeline =>
    applyTimelineOnly(state, action)

  | Actions.SetTourName(_)
  | Actions.LoadProject(_)
  | Actions.RemoveDeletedSceneId(_)
  | Actions.SetExifReport(_)
  | Actions.SetSessionId(_)
  | Actions.SetLogo(_)
  | Actions.SetMarketingSettings(_, _, _, _, _)
  | Actions.SetTripodDeadZoneEnabled(_)
  | Actions.Reset =>
    applyProjectOnly(state, action)

  | _ => applyFullPipeline(state, action)
  }
}

/* The person-edit count when the last project load was applied. A load that
   arrives after a person typed is a copy of the project that predates the edit,
   and the name it carries is older than the one on screen. */
let loadPersonEditMark: ref<int> = ref(0)

let rec reduceWithDepth = (state: state, action: Actions.action, depth: int): state => {
  switch action {
  | Actions.RestoreState(nextState) => nextState
  | Actions.Batch(actions) =>
    if depth >= maxBatchDepth {
      Logger.error(
        ~module_="Reducer",
        ~message="Max batch recursion depth exceeded; dropping nested batch",
        ~data=Logger.castToJson({"depth": depth, "maxDepth": maxBatchDepth}),
        (),
      )
      state
    } else {
      Belt.Array.reduce(actions, state, (s, a) => reduceWithDepth(s, a, depth + 1))
    }
  | _ =>
    let applied = applyRoutedPipeline(state, action)

    /* A load replaces the project's name with the payload's. When the payload is
       the same project and a person has typed a name since the last load, the
       person's name is the newer intent and the payload is a copy that predates
       it - adopting it loses the edit with the intent already clean, and the
       save then has nothing to send. Only the name is preserved: the scenes, the
       session and everything else are applied exactly as the payload says, so a
       load never leaves a stale project behind to protect a name. */
    let personEditsAtLastLoad = loadPersonEditMark.contents
    let editedSinceLastLoad = SaveIntent.personEditedSince(personEditsAtLastLoad)
    /* Same project, not just same session. A payload for another project can
       arrive in the same session (a load, an import) and its name must win; the
       scenes it names are what tells the two apart. Sharing no scene id at all
       is a different project, and an empty screen has nothing to protect. */
    let sharesScenes = applied.sceneOrder->Belt.Array.some(id =>
      state.sceneOrder->Belt.Array.some(current => current == id)
    )
    let sameSession = switch (state.sessionId, applied.sessionId) {
    /* Opaque strings, not UUIDs: the fixture's session id is "test-tour-linked"
       and a shape check would have refused to compare it at all. */
    | (Some(a), Some(b)) => a == b && sharesScenes
    /* No session id on the payload: the scenes are the only evidence there is. */
    | (_, None) => sharesScenes
    | (None, _) => false
    }
    /* Only a load may keep the person's name against the payload. This block
       used to run for every action, and its condition - "a person edited since
       the last load, and the project's name differs from what this action
       produced" - is true for every rename after the first one: the rename was
       applied and then put back to the previous name in the same reduce, so the
       field showed the new name, the project kept the old one, and the save
       carried the old one. That is the truncation and the "First Edit" stall. */
    /* A load onto an empty screen did not replace anyone's work: that is the
       boot case, where the project's own response arrives after the person has
       already typed a name into an editor with no rooms in it yet. Treating it
       as a replacement cleared the intent and the badge said "All changes
       saved" over a name the server never received. */
    let screenWasEmpty = Array.length(state.sceneOrder) == 0
    let nextState = switch action {
    | Actions.LoadProject(_) =>
      if editedSinceLastLoad &&
        (sameSession || screenWasEmpty) &&
        state.tourName != "" &&
        state.tourName != applied.tourName {
        Logger.info(
          ~module_="Reducer",
          ~message="LOAD_KEPT_PERSON_TOUR_NAME",
          ~data=Some({"kept": state.tourName, "payload": applied.tourName}),
          (),
        )
        {...applied, tourName: state.tourName}
      } else {
        applied
      }
    | _ => applied
    }

    /* The field-side history says what the field dispatched; this says what the
       project did with it. Two specs show the field holding the full name and
       the project holding two characters of it, and the commit guard is true at
       that moment, so the question is on this side of the dispatch: did the
       reducer take the name, and did something put it back afterwards. */
    let _ = switch action {
    | Actions.SetTourName(requested) =>
      %raw(`(function (g) {
        try {
          var w = window;
          var h = w.__VTB_NAME_FIELD__ || (w.__VTB_NAME_FIELD__ = []);
          h.push(g);
          if (h.length > 200) h.shift();
        } catch (e) {}
        return 0;
      })`)({
        "kind": "reduce",
        "requested": requested,
        "before": state.tourName,
        "after": nextState.tourName,
      })
    | _ => ()
    }

    /* The mark answers "has a person edited since the last load", so only a
       load may move it - and it moves even when the load changed nothing, or a
       tab that reset to the same empty state would carry every earlier edit as
       "since the last load". Advancing it on every action was the earlier bug:
       a tick or a commit between the rename and the arriving load erased the
       answer and the load cleared the edit as if nobody had touched the tab. */
    switch action {
    | Actions.LoadProject(_) | Actions.Reset => loadPersonEditMark := SaveIntent.personEditCount()
    | _ => ()
    }

    if isStructuralMutation(action) && nextState !== state {
      /* What counts as a change a person made. The load path and the passes it
         runs afterwards change the project without anyone touching it, and a tab
         that saved on those made the tab holding the real edit stale. */
      switch action {
      /* A load that hands back the work already on screen replaced nothing, so it
         must not clear the intent behind an edit made moments before it arrived.
         That is how a rename on a reopened project reached the state and was
         never sent: the load's clear landed after the edit and the autosave
         decided there was nothing to save. */
      | Actions.LoadProject(_) | Actions.Reset =>
        /* A load may only drop the intent behind work it replaced. When the
           payload is the same project and a person edited since the last load,
           the edit is newer than the copy that arrived: clearing here marked the
           tab saved, the badge said "All changes saved", and the rename was
           never sent - the sync gate found nothing dirty to send. The name is
           preserved above for the same reason; the intent behind it has to
           survive with it. */
        if !(editedSinceLastLoad && (sameSession || screenWasEmpty)) && !(screenWasEmpty && editedSinceLastLoad) {
          SaveIntent.clearUnlessSameContent(
            ~before=ProjectContentSignature.compute(state),
            ~after=ProjectContentSignature.compute(nextState),
          )
        }
      | Actions.SyncSceneNames | Actions.SetExifReport(_) | Actions.PatchSceneThumbnail(_, _) => ()
      | _ =>
        SaveIntent.markDirty()
        /* The same arm answers two questions. This is a structural mutation, so
           the tab is dirty. If the action is one a person performs, it is also a
           person edit - and that is the counter a restore may not overwrite.
           App-driven mutations mark the tab dirty and stop there. */
        switch Actions.uiActionToString(action) {
        | Some(_) => SaveIntent.markPersonEdit()
        | None => ()
        }
      }
      {...nextState, structuralRevision: nextState.structuralRevision + 1}
    } else {
      nextState
    }
  }
}

let reducer = (state: state, action: Actions.action): state => reduceWithDepth(state, action, 0)
