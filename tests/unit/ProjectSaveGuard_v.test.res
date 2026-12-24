// tests/unit/ProjectSaveGuard_v.test.res
// Saving a project with no scenes resolved false and wrote one log line, so the
// Save button did nothing visible.

open Vitest

describe("project save guard", () => {
  testAsync("saving with no scenes says why nothing was saved", async t => {
    NotificationManager.clear()
    let saved = await ProjectManager.saveProject(State.initialState)

    t->expect(saved)->Expect.toBe(false)
    let state = NotificationManager.getState()
    let notification =
      Belt.Array.concat(state.active, state.pending)->Belt.Array.getBy(n =>
        n.message == "Nothing to save yet"
      )
    switch notification {
    | Some(n) =>
      t
      ->expect(n.details)
      ->Expect.toBe(Some("Add at least one scene to the tour before saving it."))
    | None => t->expect(false)->Expect.toBe(true)
    }

    NotificationManager.clear()
  })
})
