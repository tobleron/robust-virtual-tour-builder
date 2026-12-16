open Vitest
open Types

// Lifecycle checks for hotspot numbering: after a hotspot or scene is removed,
// the forward sequence numbers must stay contiguous (1..N), unique, and must not
// point at anything that no longer exists.

let makeHotspot = (~linkId: string, ~targetSceneId: string): hotspot => {
  linkId,
  yaw: 0.0,
  pitch: 0.0,
  target: targetSceneId,
  targetSceneId: Some(targetSceneId),
  targetYaw: None,
  targetPitch: None,
  targetHfov: None,
  startYaw: None,
  startPitch: None,
  startHfov: None,
  viewFrame: None,
  waypoints: None,
  displayPitch: None,
  transition: None,
  duration: None,
  isAutoForward: None,
  sequenceOrder: None,
}

let makeScene = (~id: string, ~hotspots: array<hotspot>): scene => {
  id,
  name: id,
  file: Url(id ++ ".webp"),
  tinyFile: None,
  originalFile: None,
  hotspots,
  category: "indoor",
  floor: "ground",
  label: id,
  quality: None,
  colorGroup: None,
  _metadataSource: "test",
  categorySet: true,
  labelSet: true,
  isAutoForward: false,
  autoDwellMs: None,
  sequenceId: 0,
}

// A -> B, A -> C, B -> C (all forward), scenes in order A, B, C.
let makeState = () => {
  let sceneA = makeScene(
    ~id="A",
    ~hotspots=[
      makeHotspot(~linkId="hAB", ~targetSceneId="B"),
      makeHotspot(~linkId="hAC", ~targetSceneId="C"),
    ],
  )
  let sceneB = makeScene(~id="B", ~hotspots=[makeHotspot(~linkId="hBC", ~targetSceneId="C")])
  let sceneC = makeScene(~id="C", ~hotspots=[])
  TestUtils.createMockState(
    ~scenes=[sceneA, sceneB, sceneC],
    ~activeIndex=0,
    ~appMode=Interactive({uiMode: Viewing, navigation: IdleFsm, backgroundTask: None}),
    (),
  )
}

let forwardNumbers = (state: state): array<int> => {
  let badges = HotspotSequence.deriveBadgeByLinkId(~state)
  badges
  ->Belt.Map.String.toArray
  ->Belt.Array.keepMap(((_, badge)) =>
    switch badge {
    | HotspotSequence.Sequence(n) => Some(n)
    | _ => None
    }
  )
  ->Belt.SortArray.stableSortBy((a, b) => a - b)
}

let allHotspotLinkIds = (state: state): array<string> =>
  SceneInventory.getActiveScenes(state.inventory, state.sceneOrder)->Belt.Array.flatMap(s =>
    s.hotspots->Belt.Array.map(h => h.linkId)
  )

describe("Hotspot numbering lifecycle", () => {
  test("initial numbers are 1..N", t => {
    t->expect(forwardNumbers(makeState()))->Expect.toEqual([1, 2, 3])
  })

  test("removing a hotspot renumbers the rest without gaps", t => {
    let state = HotspotHelpers.handleRemoveHotspot(makeState(), 0, 0)
    t->expect(allHotspotLinkIds(state))->Expect.toEqual(["hAC", "hBC"])
    t->expect(forwardNumbers(state))->Expect.toEqual([1, 2])
  })

  test("deleting a scene drops hotspots that point to it and keeps numbers contiguous", t => {
    // Delete scene B (index 1): hAB is removed along with B's own hotspot hBC.
    let state = SceneOperations.handleDeleteScene(makeState(), 1)
    t->expect(allHotspotLinkIds(state))->Expect.toEqual(["hAC"])
    t->expect(forwardNumbers(state))->Expect.toEqual([1])
  })

  test("link ids stay unique after a hotspot is removed and another is added", t => {
    let usedAfterRemoval = Belt.Set.String.fromArray(
      allHotspotLinkIds(HotspotHelpers.handleRemoveHotspot(makeState(), 0, 0)),
    )
    let newId = TourLogic.generateLinkId(usedAfterRemoval)
    t->expect(Belt.Set.String.has(usedAfterRemoval, newId))->Expect.toBe(false)
  })

  test("reordering scenes keeps a hotspot being moved attached to its scene", t => {
    // Moving hotspot hBC lives in scene B (index 1). Move scene A to the end: B becomes index 0.
    let base = makeState()
    let state = {
      ...base,
      movingHotspot: Some({
        sceneIndex: 1,
        hotspotIndex: 0,
        sceneId: Some("B"),
        hotspotLinkId: Some("hBC"),
      }),
    }
    let next = SceneOperations.handleReorderScenes(state, 0, 2)
    t->expect(next.sceneOrder)->Expect.toEqual(["B", "C", "A"])
    switch next.movingHotspot {
    | Some(moving) =>
      t->expect(moving.sceneIndex)->Expect.toBe(0)
      t->expect(moving.sceneId)->Expect.toEqual(Some("B"))
    | None => t->expect("movingHotspot kept")->Expect.toBe("movingHotspot lost")
    }
  })

  test("exported tour numbers match builder numbers, also after a delete and a reorder", t => {
    let edited = SceneOperations.handleReorderScenes(
      SceneOperations.handleDeleteScene(makeState(), 1),
      0,
      1,
    )
    let builderBadges = HotspotSequence.deriveBadgeByLinkId(~state=edited)
    let exportedScenes = SceneInventory.getActiveScenes(edited.inventory, edited.sceneOrder)
    let exportState = TourTemplateHtmlSupportRenderLogic.buildSequencingState(exportedScenes)
    let exportBadges = HotspotSequence.deriveBadgeByLinkId(~state=exportState)
    t
    ->expect(Belt.Map.String.toArray(exportBadges))
    ->Expect.toEqual(Belt.Map.String.toArray(builderBadges))
  })
})
