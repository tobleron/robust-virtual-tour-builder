open Vitest
open TestUtils

let makeProjectedHotspot = (
  ~linkId: string,
  ~targetSceneId: option<string>,
  ~coords: option<Types.screenCoords>,
  ~isMovingThis=false,
): ReactHotspotLayer.projectedHotspot => {
  let baseHotspot = createMockHotspot(~id=linkId, ~target=targetSceneId->Option.getOr(""), ())
  {
    hotspot: {...baseHotspot, targetSceneId},
    hotspotIndex: 0,
    isMovingThis,
    coords,
    labelText: None,
    badge: None,
    targetSceneNumber: None,
    targetSceneId,
  }
}

describe("ReactHotspotLayer", () => {
  test(
    "deriveDuplicateStackPlacements groups same-destination hotspots under the first anchor",
    t => {
      /* h1, h2 and h4 all point at scene-b AND land on the same spot, so they
         stack. h3 points elsewhere, h5 has no target. */
      let placements = ReactHotspotLayer.deriveDuplicateStackPlacements([
        {linkId: "h1", targetSceneId: Some("scene-b"), coords: Some({x: 100.0, y: 200.0})},
        {linkId: "h2", targetSceneId: Some("scene-b"), coords: Some({x: 104.0, y: 203.0})},
        {linkId: "h3", targetSceneId: Some("scene-c"), coords: Some({x: 100.0, y: 200.0})},
        {linkId: "h4", targetSceneId: Some("scene-b"), coords: Some({x: 98.0, y: 197.0})},
        {linkId: "h5", targetSceneId: None, coords: Some({x: 100.0, y: 200.0})},
      ])

      t
      ->expect(placements->Belt.Map.String.get("h1"))
      ->Expect.toEqual(Some({anchorLinkId: "h1", stackIndex: 0}))
      t
      ->expect(placements->Belt.Map.String.get("h2"))
      ->Expect.toEqual(Some({anchorLinkId: "h1", stackIndex: 1}))
      t
      ->expect(placements->Belt.Map.String.get("h4"))
      ->Expect.toEqual(Some({anchorLinkId: "h1", stackIndex: 2}))
      t
      ->expect(placements->Belt.Map.String.get("h3"))
      ->Expect.toEqual(Some({anchorLinkId: "h3", stackIndex: 0}))
      t->expect(placements->Belt.Map.String.get("h5"))->Expect.toEqual(None)
    },
  )

  /* The defect a broker sees: five links to one room placed at different yaws
     rendered as a column down the middle, because they were grouped by
     destination alone. Different places, same destination, no stack. */
  test("hotspots that point at the same room from different places do not stack", t => {
    let placements = ReactHotspotLayer.deriveDuplicateStackPlacements([
      {linkId: "h1", targetSceneId: Some("scene-b"), coords: Some({x: 100.0, y: 200.0})},
      {linkId: "h2", targetSceneId: Some("scene-b"), coords: Some({x: 400.0, y: 210.0})},
      {linkId: "h3", targetSceneId: Some("scene-b"), coords: Some({x: 700.0, y: 220.0})},
    ])

    t
    ->expect(placements->Belt.Map.String.get("h1"))
    ->Expect.toEqual(Some({anchorLinkId: "h1", stackIndex: 0}))
    t
    ->expect(placements->Belt.Map.String.get("h2"))
    ->Expect.toEqual(Some({anchorLinkId: "h2", stackIndex: 0}))
    t
    ->expect(placements->Belt.Map.String.get("h3"))
    ->Expect.toEqual(Some({anchorLinkId: "h3", stackIndex: 0}))
  })

  test("resolveStackedCoords reuses the anchor x/y for duplicate hotspots", t => {
    let anchor = makeProjectedHotspot(
      ~linkId="h1",
      ~targetSceneId=Some("scene-b"),
      ~coords=Some({x: 100.0, y: 200.0}),
    )
    let duplicate = makeProjectedHotspot(
      ~linkId="h2",
      ~targetSceneId=Some("scene-b"),
      ~coords=Some({x: 104.0, y: 206.0}),
    )
    let placements = ReactHotspotLayer.deriveDuplicateStackPlacements([
      {linkId: "h1", targetSceneId: Some("scene-b"), coords: Some({x: 100.0, y: 200.0})},
      {linkId: "h2", targetSceneId: Some("scene-b"), coords: Some({x: 104.0, y: 206.0})},
    ])
    let hotspotByLinkId = Belt.Map.String.fromArray([("h1", anchor), ("h2", duplicate)])

    t
    ->expect(ReactHotspotLayer.resolveStackedCoords(duplicate, placements, hotspotByLinkId))
    ->Expect.toEqual(Some({x: 100.0, y: 242.0}))
  })

  test("resolveStackedCoords preserves the active hotspot while it is being moved", t => {
    let anchor = makeProjectedHotspot(
      ~linkId="h1",
      ~targetSceneId=Some("scene-b"),
      ~coords=Some({x: 100.0, y: 200.0}),
    )
    let movingDuplicate = makeProjectedHotspot(
      ~linkId="h2",
      ~targetSceneId=Some("scene-b"),
      ~coords=Some({x: 300.0, y: 400.0}),
      ~isMovingThis=true,
    )
    let placements = ReactHotspotLayer.deriveDuplicateStackPlacements([
      {linkId: "h1", targetSceneId: Some("scene-b"), coords: Some({x: 300.0, y: 400.0})},
      {linkId: "h2", targetSceneId: Some("scene-b"), coords: Some({x: 302.0, y: 401.0})},
    ])
    let hotspotByLinkId = Belt.Map.String.fromArray([("h1", anchor), ("h2", movingDuplicate)])

    t
    ->expect(ReactHotspotLayer.resolveStackedCoords(movingDuplicate, placements, hotspotByLinkId))
    ->Expect.toEqual(Some({x: 300.0, y: 400.0}))
  })

  test(
    "duplicate labels stay hidden for non-anchor hotspots and hover restore delay stays explicit",
    t => {
      let anchor = makeProjectedHotspot(
        ~linkId="h1",
        ~targetSceneId=Some("scene-b"),
        ~coords=Some({x: 100.0, y: 200.0}),
      )
      let duplicate = makeProjectedHotspot(
        ~linkId="h2",
        ~targetSceneId=Some("scene-b"),
        ~coords=Some({x: 104.0, y: 204.0}),
      )
      let placements = ReactHotspotLayer.deriveDuplicateStackPlacements([
        {linkId: "h1", targetSceneId: Some("scene-b"), coords: Some({x: 100.0, y: 200.0})},
        {linkId: "h2", targetSceneId: Some("scene-b"), coords: Some({x: 104.0, y: 204.0})},
      ])

      t
      ->expect(ReactHotspotLayer.shouldShowHotspotLabel(anchor, placements, true))
      ->Expect.toBe(true)
      t
      ->expect(ReactHotspotLayer.shouldShowHotspotLabel(duplicate, placements, true))
      ->Expect.toBe(false)
      t
      ->expect(ReactHotspotLayer.shouldShowHotspotLabel(anchor, placements, false))
      ->Expect.toBe(false)
      t
      ->expect(ReactHotspotLayer.resolveDuplicateGroupAnchorLinkId("h2", placements))
      ->Expect.toBe("h1")
      t
      ->expect(ReactHotspotLayer.resolveDuplicateGroupAnchorLinkId("orphan", placements))
      ->Expect.toBe("orphan")
      t->expect(ReactHotspotLayer.duplicateStackRestoreDelayMs)->Expect.toBe(240)
    },
  )
})
