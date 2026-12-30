/* src/core/TimelineDerivation.res */
/* The one place a timeline item is built from a link.

   A timeline item is created when a person saves a link (LinkModal) and, from
   now on, when a project arrives carrying links but no timeline - a package made
   without this app, or an older one. The second case used to leave the timeline
   empty, so the pipeline drew steps the simulation could not walk and a
   simulation of an imported tour never left the first scene.

   One construction, two callers, with the shape the simulation and the exporter
   already depend on: same id pattern, same transition, same duration. */

open Types

let itemForLink = (~linkId: string, ~sceneId: string, ~targetScene: string): timelineItem => {
  id: "step_" ++ linkId ++ "_" ++ Float.toString(Date.now()),
  linkId,
  sceneId,
  targetScene,
  transition: "fade",
  duration: 1000,
}

/* Every link in the tour, in scene order, as timeline items. */
let fromScenes = (inventory: Belt.Map.String.t<sceneEntry>, sceneOrder: array<string>): array<timelineItem> =>
  sceneOrder->Belt.Array.reduce([], (acc, sceneId) =>
    switch inventory->Belt.Map.String.get(sceneId) {
    | Some(entry) =>
      let items = entry.scene.hotspots->Belt.Array.map(h =>
        itemForLink(
          ~linkId=h.linkId,
          ~sceneId=entry.scene.id,
          ~targetScene=h.targetSceneId->Option.getOr(h.target),
        )
      )
      Belt.Array.concat(acc, items)
    | None => acc
    }
  )
