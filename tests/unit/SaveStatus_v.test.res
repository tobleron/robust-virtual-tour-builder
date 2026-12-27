/* tests/unit/SaveStatus_v.test.res */
/* The badge is the only answer a person gets to "did that save?". It has to say
   saved, unsaved, or not saved - in those words, with nothing in them that a
   person has to decode. */
open Vitest
open SaveStatus

describe("save status", () => {
  test("a saved project says so in plain words", t => {
    set(Saved)
    t->expect(get())->Expect.toEqual(Saved)
    t->expect(label(Saved))->Expect.toEqual("All changes saved")
  })

  test("an edit that has not reached the server is unsaved, not saved", t => {
    set(Unsaved)
    t->expect(label(get()))->Expect.toEqual("Unsaved changes")
    t->expect(isFailed(get()))->Expect.toBe(false)
  })

  test("a save in flight still reads unsaved", t => {
    set(Saving)
    t->expect(label(get()))->Expect.toEqual("Unsaved changes")
  })

  test("a failed save says not saved and carries no machine text", t => {
    set(Failed("HttpError: Status 500 - {\"error\":\"boom\"}"))
    t->expect(isFailed(get()))->Expect.toBe(true)
    let text = label(get())
    t->expect(text)->Expect.toEqual("Not saved")
    t->expect(String.includes(text, "Http"))->Expect.toBe(false)
    t->expect(String.includes(text, "{"))->Expect.toBe(false)
    t->expect(String.includes(text, "500"))->Expect.toBe(false)
  })

  test("subscribers hear every change", t => {
    let seen = ref([])
    let unsubscribe = subscribe(status => seen := Belt.Array.concat(seen.contents, [status]))
    set(Saving)
    set(Saved)
    unsubscribe()
    set(Unsaved)
    t->expect(Array.length(seen.contents))->Expect.toEqual(2)
  })
})
