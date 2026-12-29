/* src/systems/HotspotLine/HotspotLineUtils.res */
// @efficiency-role: util-pure

open ReBindings
open HotspotLineState

let lastFrameIds = lastFrameIds
let pathCache = pathCache
let segmentCache = segmentCache

/* Where a trip that is not a return lands in its target scene: the direction
   navigation computes from the target's first hotspot (NavigationGraph does the
   same thing when it is not a return trip). It lives here because the link
   drawing needs it too, and NavigationGraph reaches ViewerSystem, which reaches
   HotspotLine - importing it from the drawing would be a cycle. */
let nonReturnArrivalYawPitch = (scene: Types.scene): option<(float, float)> =>
  switch scene.hotspots->Belt.Array.get(0) {
  | Some(h) => Some((h.yaw -. 35.0, 0.0))
  | None => None
  }

let getCachedSplinePath = (h: Types.hotspot, controlPoints, segments) => {
  switch Nullable.toOption(JSWeakMap.get(pathCache, h)) {
  | Some(p) => p
  | None =>
    let p = PathInterpolation.getBSplinePath(controlPoints, segments)
    JSWeakMap.set(pathCache, h, p)
    p
  }
}

let getCachedFloorPath = (h: Types.hotspot, startPt, endPt, segments) => {
  switch Nullable.toOption(JSWeakMap.get(pathCache, h)) {
  | Some(p) => p
  | None =>
    let p = PathInterpolation.getFloorProjectedPath(startPt, endPt, segments)
    JSWeakMap.set(pathCache, h, p)
    p
  }
}
