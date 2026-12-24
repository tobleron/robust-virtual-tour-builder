// tests/unit/BackgroundSaveFailure_v.test.res
// Saves the user did not wait for (the delayed save after a delete, the server
// autosave) used to drop their failures. The change stayed in this browser while
// the app looked saved. They now report one warning, refreshed in place, and it
// clears when a save goes through.

open Vitest

let allNotifications = () => {
  let state = NotificationManager.getState()
  Belt.Array.concat(state.active, state.pending)
}

let failures = () =>
  allNotifications()->Belt.Array.keep(n => n.id == ProjectApi.backgroundSaveFailureId)

describe("background save failures", () => {
  test("a failed background save is reported with a sentence", t => {
    NotificationManager.clear()
    Api.ProjectApi.reportBackgroundSaveFailure("HttpError: Status 503 - <html>down</html>")

    switch failures()->Belt.Array.get(0) {
    | Some(notification) =>
      t
      ->expect(notification.message)
      ->Expect.toBe("Your latest change is not saved to the server")
      t
      ->expect(notification.details)
      ->Expect.toBe(Some("The server hit an error and could not finish the request."))
    | None => t->expect(false)->Expect.toBe(true)
    }

    NotificationManager.clear()
  })

  test("repeated failures refresh one warning instead of stacking", t => {
    NotificationManager.clear()
    Api.ProjectApi.reportBackgroundSaveFailure("RequestQueueOverflow")
    Api.ProjectApi.reportBackgroundSaveFailure("RequestQueueOverflow")
    Api.ProjectApi.reportBackgroundSaveFailure("RequestQueueOverflow")

    t->expect(Belt.Array.length(failures()))->Expect.toBe(1)

    NotificationManager.clear()
  })

  test("a save that goes through clears the warning", t => {
    NotificationManager.clear()
    Api.ProjectApi.reportBackgroundSaveFailure("RequestQueueOverflow")
    t->expect(Belt.Array.length(failures()))->Expect.toBe(1)

    Api.ProjectApi.clearBackgroundSaveFailure()

    t->expect(Belt.Array.length(failures()))->Expect.toBe(0)

    NotificationManager.clear()
  })
})
