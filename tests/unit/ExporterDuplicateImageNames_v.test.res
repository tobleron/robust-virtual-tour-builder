/* tests/unit/ExporterDuplicateImageNames_v.test.res

   A package names each room's image after the room, so two rooms that resolve to
   one image name would share one picture. The refusal is asserted here, at the
   check itself: room names are derived from "<sequence>_<label>.webp" as a tour
   loads, so the normal flow cannot build a collision and a browser spec that
   constructs one by hand would be testing a door the product does not have.
   Defence in depth stays; the unreachable path stops being a red. */

open Vitest

let room = (~id, ~name) => TestUtils.createMockScene(~id, ~name, ~label=name, ())

describe("Exporter.duplicateImageNames", () => {
  test("names the image two rooms would share", t => {
    let shared = Exporter.duplicateImageNames([
      room(~id="a", ~name="1_Kitchen.webp"),
      room(~id="b", ~name="1_Kitchen.webp"),
    ])
    t->expect(Belt.Array.length(shared))->Expect.toBe(1)
    t->expect(Belt.Array.getUnsafe(shared, 0))->Expect.toBe("1_Kitchen.webp")
  })

  test("a room's name and the same name with an extension are one image", t => {
    let shared = Exporter.duplicateImageNames([
      room(~id="a", ~name="1_Kitchen"),
      room(~id="b", ~name="1_Kitchen.webp"),
    ])
    /* Both rooms are named, because the message names the rooms: they are the
     two that would land on one image. */
    t->expect(Belt.Array.length(shared))->Expect.toBe(2)
    t->expect(Belt.Array.getUnsafe(shared, 0))->Expect.toBe("1_Kitchen")
    t->expect(Belt.Array.getUnsafe(shared, 1))->Expect.toBe("1_Kitchen.webp")
  })

  test("distinct names are not a duplicate", t => {
    let shared = Exporter.duplicateImageNames([
      room(~id="a", ~name="1_Kitchen.webp"),
      room(~id="b", ~name="2_Lobby.webp"),
    ])
    t->expect(Belt.Array.length(shared))->Expect.toBe(0)
  })

  test("one room listed twice is one room, not two sharing a name", t => {
    let kitchen = room(~id="a", ~name="1_Kitchen.webp")
    let shared = Exporter.duplicateImageNames([kitchen, kitchen])
    t->expect(Belt.Array.length(shared))->Expect.toBe(0)
  })
})
