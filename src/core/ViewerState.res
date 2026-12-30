open ReBindings

type t = {
  lastMouseEvent: Nullable.t<Dom.event>,
  guide: Nullable.t<Dom.element>,
  lastPreloadingIndex: int,
  mouseXNorm: float,
  mouseYNorm: float,
  followLoopActive: bool,
  ratchetState: ViewerTypes.ratchetState,
  lastSceneId: Nullable.t<string>,
  lastHotspotCount: int,
  lastIsLinking: bool,
  lastFloor: string,
  lastAppliedYaw: Nullable.t<float>,
  lastAppliedPitch: Nullable.t<float>,
  viewportSaveTimeout: Nullable.t<int>,
  idleSnapshotTimeout: Nullable.t<int>,
  loadSafetyTimeout: Nullable.t<int>,
  cachedFloorCircles: Nullable.t<Dom.element>, // NodeList proxy
  linkingStartPoint: Nullable.t<{"x": float, "y": float}>,
  /* A drag ends with a DOM click, and the stage click handler would read that as
  a placement. Set on mouseup when the pointer moved, cleared on mousedown and
  consumed by the next stage click. */
  ignoreNextStageClick: bool,
  /* Where the editor left each scene in this session, keyed by scene id. This is
  UI runtime state, not project state: it is never encoded into a project, an
  autosave payload, or anything the server stores, so a working view cannot
  become an authored view by accident. ViewerState.resetState clears it, and that
  runs on project load and project switch. */
  sessionViews: dict<{"yaw": float, "pitch": float}>,
  sessionViewSceneId: string,
  lastMoveX: float,
  lastMoveY: float,
  lastMoveTime: float,
  mouseVelocityX: float,
  mouseVelocityY: float,
}

let state = ref({
  lastMouseEvent: Nullable.null,
  guide: Nullable.null,
  lastPreloadingIndex: -1,
  mouseXNorm: 0.0,
  mouseYNorm: 0.0,
  followLoopActive: false,
  ratchetState: {
    pitchOffset: 0.0,
    yawOffset: 0.0,
    maxPitchOffset: 0.0,
    minPitchOffset: 0.0,
    maxYawOffset: 0.0,
    minYawOffset: 0.0,
  },
  lastSceneId: Nullable.null,
  lastHotspotCount: 0,
  lastIsLinking: false,
  lastFloor: "ground",
  lastAppliedYaw: Nullable.null,
  lastAppliedPitch: Nullable.null,
  viewportSaveTimeout: Nullable.null,
  idleSnapshotTimeout: Nullable.null,
  loadSafetyTimeout: Nullable.null,
  cachedFloorCircles: Nullable.null,
  linkingStartPoint: Nullable.null,
  ignoreNextStageClick: false,
  sessionViews: Dict.make(),
  sessionViewSceneId: "",
  lastMoveX: 0.0,
  lastMoveY: 0.0,
  lastMoveTime: 0.0,
  mouseVelocityX: 0.0,
  mouseVelocityY: 0.0,
})

/* The session working view is written from the viewer's own scene id at every
point the camera actually moves, so it cannot land on a scene the camera is not
showing. Empty id means the viewer has not loaded a scene yet. */
/* The camera's own value at the moment a drag ends, written onto the scene the
   session is working on. The viewer-id form below drops the write when the
   viewer reports an id the session has not recorded, which is exactly the
   moment a drag ends during a swap - so the stored view fell back to the
   throttled mirror, up to 250ms behind, and coming back to the room showed a
   slightly different camera than the one that was left. */
let recordSessionViewForCurrentScene = (yaw, pitch) => {
  let sceneId = state.contents.sessionViewSceneId
  if sceneId == "" {
    Logger.warn(
      ~module_="SessionView",
      ~message="SESSION_VIEW_SKIPPED_NO_SCENE",
      ~data=Some({"yaw": Float.toString(yaw)}),
      (),
    )
  }
  if sceneId != "" {
    Dict.set(state.contents.sessionViews, sceneId, {"yaw": yaw, "pitch": pitch})
    Logger.warn(
      ~module_="SessionView",
      ~message="SESSION_VIEW_STORED",
      ~data=Some({"scene": sceneId, "yaw": Float.toString(yaw)}),
      (),
    )
  }
}

let recordSessionView = (sceneId, yaw, pitch) =>
  if sceneId != "" && sceneId == state.contents.sessionViewSceneId {
    Dict.set(state.contents.sessionViews, sceneId, {"yaw": yaw, "pitch": pitch})
  }

let resetState = () => {
  // Clear any active timeouts first
  [
    state.contents.viewportSaveTimeout,
    state.contents.idleSnapshotTimeout,
    state.contents.loadSafetyTimeout,
  ]
  ->Belt.Array.keepMap(Nullable.toOption)
  ->Belt.Array.forEach(Window.clearTimeout)

  state := {
      lastMouseEvent: Nullable.null,
      guide: state.contents.guide, // Preserve guide if it's already found in DOM
      lastPreloadingIndex: -1,
      mouseXNorm: 0.0,
      mouseYNorm: 0.0,
      followLoopActive: false,
      ratchetState: {
        pitchOffset: 0.0,
        yawOffset: 0.0,
        maxPitchOffset: 0.0,
        minPitchOffset: 0.0,
        maxYawOffset: 0.0,
        minYawOffset: 0.0,
      },
      lastSceneId: Nullable.null,
      lastHotspotCount: 0,
      lastIsLinking: false,
      lastFloor: "ground",
      lastAppliedYaw: Nullable.null,
      lastAppliedPitch: Nullable.null,
      viewportSaveTimeout: Nullable.null,
      idleSnapshotTimeout: Nullable.null,
      loadSafetyTimeout: Nullable.null,
      cachedFloorCircles: Nullable.null,
      linkingStartPoint: Nullable.null,
      ignoreNextStageClick: false,
      sessionViews: Dict.make(),
      sessionViewSceneId: "",
      lastMoveX: 0.0,
      lastMoveY: 0.0,
      lastMoveTime: 0.0,
      mouseVelocityX: 0.0,
      mouseVelocityY: 0.0,
    }
}
