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
  /* A room with no hotspots yet has no entry direction, and navigation answers
     the same question with yaw 0 / pitch 0 (NavigationGraph.calculateSmartArrivalTarget
     starts from those refs and only overwrites them when the target has a
     hotspot). Answering the same way here keeps the drawn line and the arrival
     the person will actually get pointing the same direction. */
  | None => Some((0.0, 0.0))
  }

/* The cache is keyed by the hotspot, but the path depends on the hotspot's
   geometry, not just its identity: retargeting a link, moving a waypoint, or
   drawing a degenerate pair toward a different arrival all change the points
   while `h` stays the same object. Caching on `h` alone meant the first path a
   hotspot ever drew was the path it kept, which is why a link's line could stay
   in a shape its own data no longer described. The geometry is part of the key. */
let pointKey = (p: PathInterpolation.point): string =>
  Float.toString(p.yaw) ++ "," ++ Float.toString(p.pitch)

let floorKey = (startPt, endPt, segments) =>
  pointKey(startPt) ++ "|" ++ pointKey(endPt) ++ "|" ++ Int.toString(segments)

let splineKey = (controlPoints: array<PathInterpolation.point>, segments) =>
  Array.join(controlPoints->Belt.Array.map(pointKey), ";") ++ "|" ++ Int.toString(segments)

let cachedPath = (h: Types.hotspot, key, compute) =>
  switch Nullable.toOption(JSWeakMap.get(pathCache, h)) {
  | Some((cachedKey, p)) if cachedKey == key => p
  | _ =>
    let p = compute()
    JSWeakMap.set(pathCache, h, (key, p))
    p
  }

let getCachedSplinePath = (h: Types.hotspot, controlPoints, segments) =>
  cachedPath(h, splineKey(controlPoints, segments), () =>
    PathInterpolation.getBSplinePath(controlPoints, segments)
  )

let getCachedFloorPath = (h: Types.hotspot, startPt, endPt, segments) =>
  cachedPath(h, floorKey(startPt, endPt, segments), () =>
    PathInterpolation.getFloorProjectedPath(startPt, endPt, segments)
  )
