/* tests/unit/ProjectEncodingDeterminism_v.test.res */
/* The autosave decides whether to send by comparing the encoded project with
   the one it last sent. That comparison is only worth anything if the encoding
   is deterministic: the same tour must encode to the same bytes every time, and
   a real edit must change them. Map iteration order, a per-run id or a
   timestamp inside the payload would quietly break it, and the symptom would be
   a save that never happens or a save that always happens. */
open Vitest
open Types

@val external jsonStringify: JSON.t => string = "JSON.stringify"

let scene = (~id, ~name): Types.scene => {
  id,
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

let stateWith = (~tourName, ~scenes: array<Types.scene>): Types.state => {
  let inventory = scenes->Belt.Array.reduce(Belt.Map.String.empty, (acc, s) => {
    acc->Belt.Map.String.set(s.id, ({scene: s, status: Active}: Types.sceneEntry))
  })
  let sceneOrder = scenes->Belt.Array.map(s => s.id)
  {...State.initialState, tourName, inventory, sceneOrder, activeIndex: 0}
}

let encode = (state: Types.state) => jsonStringify(ProjectSystem.encodeProjectFromState(state))

describe("project encoding", () => {
  let scenes = [scene(~id="scene-1", ~name="Lobby.webp"), scene(~id="scene-2", ~name="Kitchen.webp")]

  test("the same project encodes to the same bytes twice", t => {
    let first = encode(stateWith(~tourName="D679 Test", ~scenes))
    let second = encode(stateWith(~tourName="D679 Test", ~scenes))
    t->expect(first == second)->Expect.toBe(true)
    t->expect(String.length(first) > 0)->Expect.toBe(true)
  })

  test("a changed field changes the bytes", t => {
    let before = encode(stateWith(~tourName="D679 Test", ~scenes))
    let after = encode(stateWith(~tourName="D679 Test 2", ~scenes))
    t->expect(before == after)->Expect.toBe(false)
  })

  test("a changed room name changes the bytes", t => {
    let before = encode(stateWith(~tourName="Tour", ~scenes))
    let renamed = [scene(~id="scene-1", ~name="Hall.webp"), scene(~id="scene-2", ~name="Kitchen.webp")]
    let after = encode(stateWith(~tourName="Tour", ~scenes=renamed))
    t->expect(before == after)->Expect.toBe(false)
  })

  test("reordering the scenes changes the bytes", t => {
    let before = encode(stateWith(~tourName="Tour", ~scenes))
    let reversed = [scene(~id="scene-2", ~name="Kitchen.webp"), scene(~id="scene-1", ~name="Lobby.webp")]
    let after = encode(stateWith(~tourName="Tour", ~scenes=reversed))
    t->expect(before == after)->Expect.toBe(false)
  })
})
