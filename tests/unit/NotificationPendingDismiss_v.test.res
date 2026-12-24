// tests/unit/NotificationPendingDismiss_v.test.res
// An auto-dismiss timer runs for queued toasts too. When it fired while the
// toast was still waiting, the toast stayed in the queue and was shown minutes
// later, describing an operation that was already over.

open Vitest
open NotificationTypes

let wait = (ms: int): Promise.t<unit> =>
  Promise.make((resolve, _reject) => {
    let _ = ReBindings.Window.setTimeout(() => resolve(), ms)
  })

let makeNotif = (~message: string, ~duration: int): notification => {
  {
    id: "",
    importance: Info,
    context: Operation("audit_lifecycle"),
    message,
    details: None,
    action: None,
    duration,
    dismissible: true,
    createdAt: Date.now(),
  }
}

describe("queued notification dismissal", () => {
  testAsync("a queued toast does not outlive its own auto-dismiss timer", async t => {
    NotificationManager.clear()
    NotificationManager.dispatch(makeNotif(~message="hold-1", ~duration=8000))
    NotificationManager.dispatch(makeNotif(~message="hold-2", ~duration=8000))
    NotificationManager.dispatch(makeNotif(~message="hold-3", ~duration=8000))
    // Slots are full, so this one waits in the queue with a short timer.
    NotificationManager.dispatch(makeNotif(~message="stale", ~duration=100))

    t
    ->expect(Belt.Array.length(NotificationManager.getState().pending))
    ->Expect.toBe(1)

    await wait(300)

    let state = NotificationManager.getState()
    t->expect(Belt.Array.length(state.pending))->Expect.toBe(0)
    t->expect(state.active->Belt.Array.some(n => n.message == "stale"))->Expect.toBe(false)
    NotificationManager.clear()
  })
})
