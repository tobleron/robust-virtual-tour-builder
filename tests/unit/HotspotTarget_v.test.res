open Vitest
open Types

/* Guards the equivalence between HotspotTarget.resolveScene (a scan) and any
   future index built to replace it. A hotspot pointing at the wrong room is a
   customer walking into the wrong part of a building, so the hard cases live
   here rather than in a probe over a fixture that happens not to contain them:
   duplicate canonical names, targetSceneId disagreeing with target, refs that
   need canonicalising, and refs that match nothing. */

let makeHotspot = (~linkId: string, ~target: string, ~targetSceneId: option<string>): hotspot => {
  linkId,
  yaw: 0.0,
  pitch: 0.0,
  target,
  targetSceneId,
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

let makeScene = (~id: string, ~name: string): scene => {
  id,
  name,
  file: Url(id ++ ".webp"),
  tinyFile: None,
  originalFile: None,
  hotspots: [],
  category: "indoor",
  floor: "ground",
  label: id,
  quality: None,
  colorGroup: None,
  _metadataSource: "test",
  categorySet: true,
  labelSet: true,
  isAutoForward: false,
  sequenceId: 0,
}

let resolvedId = (scenes, hotspot) =>
  HotspotTarget.resolveScene(scenes, hotspot)->Option.map(scene => scene.id)

describe("HotspotTarget.resolveScene", () => {
  test("two scenes that canonicalise to the same name: the earlier one wins", t => {
    let scenes = [makeScene(~id="A", ~name="Lobby"), makeScene(~id="B", ~name="lobby")]
    let hotspot = makeHotspot(~linkId="h1", ~target="LOBBY", ~targetSceneId=None)
    t->expect(resolvedId(scenes, hotspot))->Expect.toEqual(Some("A"))
  })

  test("targetSceneId wins over target when they name different scenes", t => {
    let scenes = [makeScene(~id="A", ~name="A"), makeScene(~id="B", ~name="B")]
    let hotspot = makeHotspot(~linkId="h2", ~target="A", ~targetSceneId=Some("B"))
    t->expect(resolvedId(scenes, hotspot))->Expect.toEqual(Some("B"))
  })

  test("a ref is canonicalised before it is matched", t => {
    let scenes = [makeScene(~id="Scene C", ~name="Scene C")]
    let refs = [
      "assets/images/Scene C.webp",
      "./Scene C.webp",
      "\\Scene C.WEBP",
      "/scene c.webp",
      "  Scene C.webp  ",
    ]
    refs->Belt.Array.forEach(ref => {
      let hotspot = makeHotspot(~linkId="h3", ~target=ref, ~targetSceneId=None)
      t->expect(resolvedId(scenes, hotspot))->Expect.toEqual(Some("Scene C"))
    })
  })

  test("a ref that matches nothing resolves to nothing, not to the first scene", t => {
    let scenes = [makeScene(~id="A", ~name="A"), makeScene(~id="B", ~name="B")]
    let hotspot = makeHotspot(~linkId="h4", ~target="no-such-room.webp", ~targetSceneId=None)
    t->expect(resolvedId(scenes, hotspot))->Expect.toEqual(None)
  })

  test("an empty ref resolves to nothing", t => {
    let scenes = [makeScene(~id="A", ~name="A")]
    let hotspot = makeHotspot(~linkId="h5", ~target="   ", ~targetSceneId=None)
    t->expect(resolvedId(scenes, hotspot))->Expect.toEqual(None)
  })
})
