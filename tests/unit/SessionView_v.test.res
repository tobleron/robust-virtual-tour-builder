open Vitest

/* The session working view is UI runtime state: it is recorded under the
viewer's own scene id, which is the scene whose camera was dragged. It used to
also require that id to match an "armed" scene, and that comparison could only
ever drop a real write - a drag that ended during a swap reported an id the
armed field had not caught up with yet, so the write vanished. Only an empty id,
which means the viewer has not loaded a scene, is skipped. */
describe("SessionView", () => {
  test("records under the viewer's own scene id", t => {
    ViewerState.resetState()
    ViewerState.state := {...ViewerState.state.contents, sessionViewSceneId: "scene-a"}

    ViewerState.recordSessionView("scene-a", 42.0, 1.5)
    ViewerState.recordSessionView("scene-b", 99.0, 0.0)
    ViewerState.recordSessionView("", 7.0, 0.0)

    t->expect(Dict.get(ViewerState.state.contents.sessionViews, "scene-a")->Option.isSome)->Expect.toBe(true)
    t->expect(Dict.get(ViewerState.state.contents.sessionViews, "scene-b")->Option.isSome)->Expect.toBe(true)
    t->expect(Dict.get(ViewerState.state.contents.sessionViews, "")->Option.isSome)->Expect.toBe(false)
    t->expect(Dict.keysToArray(ViewerState.state.contents.sessionViews)->Array.length)->Expect.toBe(2)
  })

  test("resetState clears the session views", t => {
    ViewerState.state := {...ViewerState.state.contents, sessionViewSceneId: "scene-a"}
    ViewerState.recordSessionView("scene-a", 10.0, 0.0)
    t->expect(Dict.get(ViewerState.state.contents.sessionViews, "scene-a")->Option.isSome)->Expect.toBe(true)

    ViewerState.resetState()

    t->expect(Dict.get(ViewerState.state.contents.sessionViews, "scene-a")->Option.isSome)->Expect.toBe(false)
    t->expect(ViewerState.state.contents.sessionViewSceneId)->Expect.toBe("")
  })
})
