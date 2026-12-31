open Types

let normalizeRef = (value: string): string =>
  value
  ->String.trim
  ->String.replaceRegExp(/\\/g, "/")
  ->String.replaceRegExp(/^\.\//, "")
  ->String.replaceRegExp(/^\//, "")
  ->String.replaceRegExp(/^assets\/images\//, "")

let canonicalRef = (value: string): string =>
  value->normalizeRef->UrlUtils.stripExtension->String.toLowerCase

let sceneMatchesRef = (scene: scene, refValue: string): bool => {
  let normalized = canonicalRef(refValue)
  if normalized == "" {
    false
  } else {
    canonicalRef(scene.id) == normalized || canonicalRef(scene.name) == normalized
  }
}

/* One canonical-ref index per scenes array. resolveScene used to scan the whole
   scene list for every lookup, and the traversal resolves every hotspot on every
   derivation: a single 29-scene import made 183,903 of those scans, about 2,600
   per dispatch. The index keeps the scan's semantics exactly:
   - keyed on the canonical id AND the canonical name, because a hotspot may
     point at either;
   - built in array order with set-if-absent, so the FIRST scene whose id or
     name matches wins, which is what Belt.Array.getBy did;
   - rebuilt whenever the scenes array is a different array, never patched in
     place, so a deleted scene cannot survive in the index. */
let sceneIndexCache: ref<option<(Obj.t, Belt.Map.String.t<scene>)>> = ref(None)

let sceneIndex = (scenes: array<scene>): Belt.Map.String.t<scene> =>
  switch sceneIndexCache.contents {
  | Some((cachedScenes, index)) if cachedScenes === Obj.magic(scenes) => index
  | _ =>
    let index = scenes->Belt.Array.reduce(Belt.Map.String.empty, (acc, scene) => {
      let acc = if acc->Belt.Map.String.has(canonicalRef(scene.id)) {
        acc
      } else {
        acc->Belt.Map.String.set(canonicalRef(scene.id), scene)
      }
      if acc->Belt.Map.String.has(canonicalRef(scene.name)) {
        acc
      } else {
        acc->Belt.Map.String.set(canonicalRef(scene.name), scene)
      }
    })
    sceneIndexCache.contents = Some((Obj.magic(scenes), index))
    index
  }

let resolveRef = (scenes: array<scene>, refValue: string): option<scene> => {
  let key = canonicalRef(refValue)
  if key == "" {
    None
  } else {
    sceneIndex(scenes)->Belt.Map.String.get(key)
  }
}

let resolveScene = (scenes: array<scene>, hotspot: hotspot): option<scene> => {

  let byId = switch hotspot.targetSceneId {
  | Some(targetSceneId) => resolveRef(scenes, targetSceneId)
  | None => None
  }
  switch byId {
  | Some(scene) => Some(scene)
  | None => resolveRef(scenes, hotspot.target)
  }
}

let resolveSceneId = (scenes: array<scene>, hotspot: hotspot): option<string> =>
  resolveScene(scenes, hotspot)->Option.map(scene => scene.id)

let resolveSceneIndex = (scenes: array<scene>, hotspot: hotspot): option<int> =>
  resolveSceneId(scenes, hotspot)->Option.flatMap(sceneId =>
    scenes->Belt.Array.getIndexBy(scene => scene.id == sceneId)
  )

let pointsToScene = (hotspot: hotspot, scene: scene): bool => {
  let byId = switch hotspot.targetSceneId {
  | Some(targetSceneId) => sceneMatchesRef(scene, targetSceneId)
  | None => false
  }
  byId || sceneMatchesRef(scene, hotspot.target)
}

let withCanonicalTargetId = (scenes: array<scene>, hotspot: hotspot): hotspot =>
  switch resolveSceneId(scenes, hotspot) {
  | Some(targetSceneId) => {...hotspot, targetSceneId: Some(targetSceneId)}
  | None => hotspot
  }

let hydrateSceneHotspots = (allScenes: array<scene>, current: scene): scene => {
  let hotspots = current.hotspots->Belt.Array.map(h => withCanonicalTargetId(allScenes, h))
  {...current, hotspots}
}

let hydrateScenesHotspots = (scenes: array<scene>): array<scene> =>
  scenes->Belt.Array.map(scene => hydrateSceneHotspots(scenes, scene))
