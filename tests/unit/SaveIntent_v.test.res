/* tests/unit/SaveIntent_v.test.res */
/* A tab writes only when a person changed something in it. The load path
   changes the project on its own - room names are normalised, a thumbnail is
   patched, the project arrives - and a tab that saved on those advanced the
   server's version and made the tab holding the real edit stale. */
open Vitest
open Actions
open Types

let createScene = name => {
  let sc: Types.scene = {
    id: name,
    name,
    file: Obj.magic(name),
    tinyFile: None,
    originalFile: None,
    hotspots: [],
    category: "indoor",
    floor: "ground",
    label: "",
    quality: None,
    colorGroup: None,
    _metadataSource: "user",
    categorySet: false,
    labelSet: false,
    isAutoForward: false,
    sequenceId: 1,
  }
  sc
}

let stateWithScenes = (~scenes: array<Types.scene>): Types.state => {
  let inventory = scenes->Belt.Array.reduce(Belt.Map.String.empty, (acc, s) => {
    acc->Belt.Map.String.set(s.id, ({scene: s, status: Active}: Types.sceneEntry))
  })
  let sceneOrder = scenes->Belt.Array.map(s => s.id)
  {...State.initialState, inventory, sceneOrder, activeIndex: 0}
}

describe("save intent", () => {
  test("a change a person makes marks the tab dirty", t => {
    SaveIntent.clear()
    let state = stateWithScenes(~scenes=[createScene("scene1.webp")])
    let _ = Reducer.reducer(state, SetTourName("My tour"))
    t->expect(SaveIntent.isDirty())->Expect.toBe(true)
  })

  test("loading a project clears it", t => {
    SaveIntent.markDirty()
    let state = stateWithScenes(~scenes=[createScene("scene1.webp")])
    let payload = JSON.parseOrThrow(`{"tourName": "Loaded", "scenes": [{"id": "p1", "name": "a.webp", "file": "a.webp", "hotspots": []}]}`)
    let _ = Reducer.reducer(state, LoadProject(payload))
    t->expect(SaveIntent.isDirty())->Expect.toBe(false)
  })

  test("a successful save clears it", t => {
    SaveIntent.markDirty()
    SaveIntent.clear()
    t->expect(SaveIntent.isDirty())->Expect.toBe(false)
  })

  test("the name normalisation the load runs does not mark it dirty", t => {
    SaveIntent.clear()
    let state = stateWithScenes(~scenes=[createScene("scene1.webp")])
    let _ = Reducer.reducer(state, SyncSceneNames)
    t->expect(SaveIntent.isDirty())->Expect.toBe(false)
  })
})
