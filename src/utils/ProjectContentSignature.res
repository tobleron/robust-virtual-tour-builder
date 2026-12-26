/* A cheap, stable signature of what a project contains: its name and the scenes
   it holds, in order. Two states with the same signature hold the same work,
   which is what decides whether a local draft is worth telling the person about
   or is only "newer" because opening the project wrote it. */

let compute = (state: Types.state): string =>
  state.tourName ++
  "|" ++
  SceneInventory.getActiveScenes(state.inventory, state.sceneOrder)
  ->Belt.Array.map(scene => scene.id ++ ":" ++ scene.name)
  ->Array.join(",")
