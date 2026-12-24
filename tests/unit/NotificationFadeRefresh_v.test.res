// tests/unit/NotificationFadeRefresh_v.test.res
// A toast refreshed while it fades out kept its fade timer, so it was dismissed
// 360 ms after being refreshed: the message appeared and vanished again.

open Vitest
open NotificationTypes

let wait = (ms: int): Promise.t<unit> =>
  Promise.make((resolve, _reject) => {
    let _ = ReBindings.Window.setTimeout(() => resolve(), ms)
  })

let makeNotif = (~message: string): notification => {
  {
    id: "",
    importance: Info,
    context: Operation("audit_lifecycle"),
    message,
    details: None,
    action: None,
    duration: 8000,
    dismissible: true,
    createdAt: Date.now(),
  }
}

describe("notification fade-out", () => {
  testAsync("a toast refreshed during fade-out stays visible", async t => {
    NotificationManager.clear()
    NotificationManager.dispatch(makeNotif(~message="first"))
    NotificationManager.dispatch(makeNotif(~message="second"))
    NotificationManager.dispatch(makeNotif(~message="third"))
    // Slots are full, so this one queues and starts the oldest fading out.
    NotificationManager.dispatch(makeNotif(~message="fourth"))

    t
    ->expect(Belt.Array.length(NotificationManager.getState().fadingOut))
    ->Expect.toBe(1)

    // The same message arrives again while the toast is fading out.
    NotificationManager.dispatch(makeNotif(~message="first"))
    await wait(600)

    let state = NotificationManager.getState()
    t
    ->expect(state.active->Belt.Array.some(n => n.message == "first"))
    ->Expect.toBe(true)
    t->expect(Belt.Array.length(state.fadingOut))->Expect.toBe(0)
    NotificationManager.clear()
  })
})
