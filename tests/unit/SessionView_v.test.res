open Vitest

/* The session working view is UI runtime state: it is recorded only for the
scene the camera is armed on, and it is cleared by the same reset that clears
the rest of the viewer state, which is what runs on project load, project
switch and new project. */
describe("SessionView", () => {
  test("records only for the armed scene", t => {
    ViewerState.resetState()
    ViewerState.state := {...ViewerState.state.contents, sessionViewSceneId: "scene-a"}

    ViewerState.recordSessionView("scene-a", 42.0, 1.5)
    ViewerState.recordSessionView("scene-b", 99.0, 0.0)
    ViewerState.recordSessionView("", 7.0, 0.0)

    t->expect(Dict.get(ViewerState.state.contents.sessionViews, "scene-a")->Option.isSome)->Expect.toBe(true)
    t->expect(Dict.get(ViewerState.state.contents.sessionViews, "scene-b")->Option.isSome)->Expect.toBe(false)
    t->expect(Dict.keysToArray(ViewerState.state.contents.sessionViews)->Array.length)->Expect.toBe(1)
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
