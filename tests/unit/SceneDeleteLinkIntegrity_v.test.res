/* tests/unit/SceneDeleteLinkIntegrity_v.test.res

   Deleting a scene is immediate with an undo window, so the guarantees a user
   relies on are: nothing is left pointing at the removed scene, and undo puts
   the scene and every link back. These run the app's own reducer and snapshot
   code rather than a mock. */

open Vitest
open Actions
open Types

let interactive: Types.appMode = Interactive({
  uiMode: Viewing,
  navigation: IdleFsm,
  backgroundTask: None,
})

/* a -> b -> c, so b has an inbound link (from a) and an outbound link (to c). */
let threeLinkedScenes = () => {
  let toB = TestUtils.createMockHotspot(~id="h-a-b", ~target="b_name", ())
  let toC = TestUtils.createMockHotspot(~id="h-b-c", ~target="c_name", ())
  let a = TestUtils.createMockScene(~id="a", ~name="a_name", ~hotspots=[toB], ())
  let b = TestUtils.createMockScene(~id="b", ~name="b_name", ~hotspots=[toC], ())
  let c = TestUtils.createMockScene(~id="c", ~name="c_name", ())
  (a, b, c)
}

let activeScenes = (state: Types.state) =>
  SceneInventory.getActiveScenes(state.inventory, state.sceneOrder)

let danglingTargets = (state: Types.state, removed: Types.scene) =>
  activeScenes(state)
  ->Belt.Array.flatMap(entry => entry.hotspots)
  ->Belt.Array.keep(hotspot => HotspotTarget.pointsToScene(hotspot, removed))

let floorsOf = (state: Types.state) =>
  activeScenes(state)
  ->Belt.Array.map(entry => entry.floor)
  ->Belt.Array.reduce([], (acc, floor) => acc->Belt.Array.some(f => f == floor) ? acc : Belt.Array.concat(acc, [floor]))

let floorsById = (state: Types.state) =>
  activeScenes(state)->Belt.Array.map(entry => (entry.id, entry.floor))

let linkIdsOf = (state: Types.state, sceneId: string) =>
  activeScenes(state)
  ->Belt.Array.keep(entry => entry.id == sceneId)
  ->Belt.Array.flatMap(entry => entry.hotspots)
  ->Belt.Array.map(hotspot => hotspot.linkId)

describe("Scene delete: link integrity", () => {
  test("deleting a scene leaves no hotspot pointing at it", t => {
    let (a, b, c) = threeLinkedScenes()
    let state = TestUtils.createMockState(
      ~scenes=[a, b, c],
      ~activeIndex=1,
      ~appMode=interactive,
      (),
    )

    let result = Reducer.reducer(state, DeleteScene(1))

    t->expect(activeScenes(result)->Array.length)->Expect.toBe(2)
    t->expect(danglingTargets(result, b)->Array.length)->Expect.toBe(0)
    /* The scene that linked to b keeps its own identity and loses only that link. */
    t->expect(linkIdsOf(result, "a")->Array.length)->Expect.toBe(0)
    t->expect(linkIdsOf(result, "c")->Array.length)->Expect.toBe(0)
  })

  test("deleting a scene keeps floor and scene counts consistent", t => {
    let (a, b, c) = threeLinkedScenes()
    let state = TestUtils.createMockState(
      ~scenes=[a, b, c],
      ~activeIndex=1,
      ~appMode=interactive,
      (),
    )

    let result = Reducer.reducer(state, DeleteScene(1))

    t->expect(Array.length(result.sceneOrder))->Expect.toBe(2)
    t->expect(Array.length(activeScenes(result)))->Expect.toBe(2)
    /* Every remaining scene keeps the floor it was on. */
    t->expect(floorsById(result))->Expect.toEqual(
      floorsById(state)->Belt.Array.keep(((id, _floor)) => id != "b"),
    )
    t->expect(result.activeIndex >= 0)->Expect.toBe(true)
    t->expect(result.activeIndex < Array.length(activeScenes(result)))->Expect.toBe(true)
  })

  test("undo restores the scene with its inbound and outbound links", t => {
    let (a, b, c) = threeLinkedScenes()
    let state = TestUtils.createMockState(
      ~scenes=[a, b, c],
      ~activeIndex=1,
      ~appMode=interactive,
      (),
    )

    /* This is the pair the undo toast performs: capture, then rollback. */
    let snapshotId = StateSnapshot.capture(state, DeleteScene(1))
    let deleted = Reducer.reducer(state, DeleteScene(1))
    t->expect(activeScenes(deleted)->Array.length)->Expect.toBe(2)

    let restored = switch StateSnapshot.rollback(snapshotId) {
    | Some(s) => s
    | None => JsError.throwWithMessage("undo: rollback returned no state")
    }

    t->expect(activeScenes(restored)->Array.length)->Expect.toBe(3)
    t->expect(danglingTargets(restored, b)->Array.length)->Expect.toBe(1)
    t->expect(linkIdsOf(restored, "a"))->Expect.toEqual(["h-a-b"])
    t->expect(linkIdsOf(restored, "b"))->Expect.toEqual(["h-b-c"])
    t->expect(floorsOf(restored))->Expect.toEqual(floorsOf(state))
  })
})
