/* tests/unit/SceneDeleteExportIntegrity_v.test.res

   What a user gets out of the app is the export. Deleting a scene and undoing
   it must leave the exported project document consistent: the export's live
   scene list must not carry a link to a scene that is no longer there, and undo
   must put the links back. These run the app's own encoder on the real state. */

open Vitest
open Actions
open Types

let interactive: Types.appMode = Interactive({
  uiMode: Viewing,
  navigation: IdleFsm,
  backgroundTask: None,
})

let threeLinkedScenes = () => {
  let toB = TestUtils.createMockHotspot(~id="h-a-b", ~target="b_name", ())
  let toC = TestUtils.createMockHotspot(~id="h-b-c", ~target="c_name", ())
  let a = TestUtils.createMockScene(~id="a", ~name="a_name", ~hotspots=[toB], ())
  let b = TestUtils.createMockScene(~id="b", ~name="b_name", ~hotspots=[toC], ())
  let c = TestUtils.createMockScene(~id="c", ~name="c_name", ())
  (a, b, c)
}

/* The exported document's "scenes" field, which is the live scene list a
   viewer of the published tour reads. It is sliced out of the encoded project
   rather than decoded field by field, because the point here is what the
   export writes, not how it is shaped. */
let exportedScenesText = (state: Types.state): string => {
  let text = JSON.stringify(ProjectSystem.encodeProjectFromState(state))
  let start = String.indexOf(text, "\"scenes\":")
  let finish = String.indexOf(text, "\"inventory\":")
  if start >= 0 && finish > start {
    String.slice(~start, ~end=finish, text)
  } else {
    ""
  }
}

describe("Scene delete: what the export contains", () => {
  test("the export after a delete has no link to the removed scene", t => {
    let (a, b, c) = threeLinkedScenes()
    let state = TestUtils.createMockState(
      ~scenes=[a, b, c],
      ~activeIndex=1,
      ~appMode=interactive,
      (),
    )

    let deleted = Reducer.reducer(state, DeleteScene(1))
    let text = exportedScenesText(deleted)

    t->expect(String.length(text) > 0)->Expect.toBe(true)
    t->expect(String.includes(text, "a_name"))->Expect.toBe(true)
    t->expect(String.includes(text, "c_name"))->Expect.toBe(true)
    /* The removed scene, and any hotspot aimed at it, must not be in the
       exported live scenes. */
    t->expect(String.includes(text, "b_name"))->Expect.toBe(false)
  })

  test("the export after undo carries every scene and both links again", t => {
    let (a, b, c) = threeLinkedScenes()
    let state = TestUtils.createMockState(
      ~scenes=[a, b, c],
      ~activeIndex=1,
      ~appMode=interactive,
      (),
    )

    let snapshotId = StateSnapshot.capture(state, DeleteScene(1))
    let _deleted = Reducer.reducer(state, DeleteScene(1))
    let restored = switch StateSnapshot.rollback(snapshotId) {
    | Some(s) => s
    | None => JsError.throwWithMessage("undo: rollback returned no state")
    }

    let text = exportedScenesText(restored)
    t->expect(String.length(text) > 0)->Expect.toBe(true)
    t->expect(String.includes(text, "a_name"))->Expect.toBe(true)
    t->expect(String.includes(text, "b_name"))->Expect.toBe(true)
    t->expect(String.includes(text, "c_name"))->Expect.toBe(true)
    /* a's link to b and b's link to c are both back in the export. */
    t->expect(String.includes(text, "h-a-b"))->Expect.toBe(true)
    t->expect(String.includes(text, "h-b-c"))->Expect.toBe(true)
  })
})
