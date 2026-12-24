// tests/unit/OptimisticActionDetails_v.test.res
// A rolled back action told the user "Action failed" and nothing else: the
// reason was logged and dropped.

open Vitest

describe("optimistic action rollback", () => {
  testAsync("a rolled back action says why it was reverted", async t => {
    NotificationManager.clear()
    let _ = await OptimisticAction.execute(
      ~action=Actions.SetTourName("Audit"),
      ~apiCall=(_state): Promise.t<result<unit, string>> =>
        Promise.resolve(Error("HttpError: Status 500 - <html>boom</html>")),
      ~getState=() => State.initialState,
      ~getDispatch=() => (_ => ()),
      ~onRollback=_ => (),
    )

    let state = NotificationManager.getState()
    let notification =
      Belt.Array.concat(state.active, state.pending)->Belt.Array.getBy(n =>
        n.message == "Action failed. Changes have been reverted."
      )
    switch notification {
    | Some(n) =>
      t
      ->expect(n.details)
      ->Expect.toBe(Some("The server hit an error and could not finish the request."))
    | None => t->expect(false)->Expect.toBe(true)
    }

    NotificationManager.clear()
  })
})
