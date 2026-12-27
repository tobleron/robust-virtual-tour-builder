/* tests/unit/ProjectConnectivity_v.test.res

   Publishing is refused while any scene has no room name. The message is the
   only thing the person sees when that happens, so it has to name the scene the
   way they see it in the tour, not by the uploaded file's name. */

open Vitest

let labelled = (~id, ~name, ~label) => TestUtils.createMockScene(~id, ~name, ~label, ())

describe("ProjectConnectivity.validateTags", () => {
  test("names the scene by its place in the tour, not by the uploaded file", t => {
    let kitchen = labelled(~id="a", ~name="001_kitchen.jpg", ~label="Kitchen")
    let uploaded = labelled(~id="b", ~name="004_Untagged.webp", ~label="untagged")

    switch ProjectConnectivity.validateTags([kitchen, uploaded]) {
    | Ok() => t->expect("Ok")->Expect.toBe("Error")
    | Error({message, count}) =>
      t->expect(count)->Expect.toBe(1)
      t->expect(message)->Expect.String.toContain("Scene 2")
      t->expect(message)->Expect.String.toContain("room name")
      // The uploaded file name is what the exporter sees; the person does not.
      t->expect(String.includes(message, "004_Untagged"))->Expect.toBe(false)
    }
  })

  test("counts every scene that still needs a room and lists their positions", t => {
    let first = labelled(~id="a", ~name="001_a.jpg", ~label="untagged")
    let second = labelled(~id="b", ~name="002_b.jpg", ~label="Hall")
    let third = labelled(~id="c", ~name="003_c.jpg", ~label="Untagged")

    switch ProjectConnectivity.validateTags([first, second, third]) {
    | Ok() => t->expect("Ok")->Expect.toBe("Error")
    | Error({message, count}) =>
      t->expect(count)->Expect.toBe(2)
      t->expect(message)->Expect.String.toContain("Scenes")
      t->expect(message)->Expect.String.toContain("1")
      t->expect(message)->Expect.String.toContain("3")
    }
  })

  test("passes when every scene has a room name", t => {
    let kitchen = labelled(~id="a", ~name="001_a.jpg", ~label="Kitchen")
    let hall = labelled(~id="b", ~name="002_b.jpg", ~label="Hall")

    switch ProjectConnectivity.validateTags([kitchen, hall]) {
    | Ok() => t->expect(true)->Expect.toBe(true)
    | Error({message}) => t->expect(message)->Expect.toBe("no error")
    }
  })
  /* The message used to say "Name the room with the # button on that scene",
     and there was no such button anywhere in the builder. It now names the
     control that exists: the scene row's ⋯ menu. */
  test("points at the control that exists", t => {
    let uploaded = labelled(~id="a", ~name="004_Untagged.webp", ~label="untagged")

    switch ProjectConnectivity.validateTags([uploaded]) {
    | Ok() => t->expect("Ok")->Expect.toBe("Error")
    | Error({message}) =>
      t->expect(message)->Expect.String.toContain("Name this room")
      t->expect(String.includes(message, "# button"))->Expect.toBe(false)
    }
  })
})
