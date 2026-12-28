/* src/systems/ProjectConnectivity.res */
open Types

let maxSceneNamesInMessage = 2

let truncateSceneList = (names: array<string>): string => {
  let count = Belt.Array.length(names)
  if count <= maxSceneNamesInMessage {
    names->Array.joinUnsafe(", ")
  } else {
    let shown =
      names->Belt.Array.slice(~offset=0, ~len=maxSceneNamesInMessage)->Array.joinUnsafe(", ")
    shown ++ " +" ++ Belt.Int.toString(count - maxSceneNamesInMessage) ++ " more"
  }
}

type validationError = {
  message: string,
  scenes: string,
  count: int,
}

/**
 * Returns a list of scenes that have no hotspots pointing to valid scenes within the same set.
 * These are "dead ends".
 */
let findScenesWithoutExits = (scenes: array<scene>) => {
  let sceneIds = scenes->Belt.Array.map(s => s.id)->Belt.Set.String.fromArray

  scenes->Belt.Array.keep(s => {
    let hasValidExit = s.hotspots->Belt.Array.some(h => {
      switch h.targetSceneId {
      | Some(tid) => Belt.Set.String.has(sceneIds, tid)
      | None => false
      }
    })
    !hasValidExit
  })
}

/**
 * Validates that all scenes have tags (labels).
 */
let validateTags = (scenes: array<scene>): result<unit, validationError> => {
  // Name the scene by where it sits in the tour. The scene's own name is the
  // uploaded file's name for anything the app has not labelled yet
  // ("004_Untagged.webp"), which tells the person reading the message nothing
  // about which room in their tour still needs naming.
  let positions = scenes->Belt.Array.reduceWithIndex([], (acc, scene, index) => {
    let label = scene.label->String.trim
    let hasNoRoom = label == "" || String.toLowerCase(label) == "untagged"
    hasNoRoom ? Belt.Array.concat(acc, [Belt.Int.toString(index + 1)]) : acc
  })

  let count = Belt.Array.length(positions)
  if count > 0 {
    let shown = truncateSceneList(positions)
    let msg = if count == 1 {
      "Scene " ++
      shown ++
      " has no room name yet. Name the room from the ⋯ menu on that scene's row - Name this room."
    } else {
      "Scenes " ++
      shown ++
      " have no room name yet. Name each room from the ⋯ menu on its scene row - Name this room."
    }
    Error({message: msg, scenes: shown, count})
  } else {
    Ok()
  }
}

/**
 * Validates that all scenes in a sequence have exits, except optionally the last one.
 */
let validateConnectivity = (scenes: array<scene>, ~allowLastDeadEnd=true): result<
  unit,
  validationError,
> => {
  let scenesWithoutExits = scenes->Belt.Array.keepWithIndex((s, idx) => {
    let isLastScene = idx == Belt.Array.length(scenes) - 1
    if isLastScene && allowLastDeadEnd {
      false
    } else {
      let hasValidExit = s.hotspots->Belt.Array.some(h => {
        switch h.targetSceneId {
        | Some(tid) => scenes->Belt.Array.some(es => es.id == tid)
        | None => false
        }
      })
      !hasValidExit
    }
  })

  if Belt.Array.length(scenesWithoutExits) > 0 {
    let sceneNames = truncateSceneList(
      scenesWithoutExits->Belt.Array.map(s => s.label != "" ? s.label : s.name),
    )

    let msg = "Missing link: " ++ sceneNames
    Error({
      message: msg,
      scenes: sceneNames,
      count: Belt.Array.length(scenesWithoutExits),
    })
  } else {
    Ok()
  }
}

/**
 * Combined validation for export and teaser generation.
 */
let validateProjectForGeneration = (scenes: array<scene>): result<unit, validationError> => {
  switch validateTags(scenes) {
  | Error(e) => Error(e)
  | Ok() => validateConnectivity(scenes, ~allowLastDeadEnd=true)
  }
}
