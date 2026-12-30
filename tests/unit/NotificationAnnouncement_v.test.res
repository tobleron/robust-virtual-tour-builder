// tests/unit/NotificationAnnouncement_v.test.res
// The toast container was a live region and every toast inside it was one too,
// so a screen reader could announce the same message twice.

open Vitest
open ReBindings

let wait = (ms: int): Promise.t<unit> =>
  Promise.make((resolve, _reject) => {
    let _ = Window.setTimeout(() => resolve(), ms)
  })

/* The toast is rendered on a frame after the dispatch. A fixed 100ms was enough
on an idle machine and not on a loaded one: the test then read zero alerts and
failed, with nothing wrong in the app. Wait for the condition with a deadline. */
let waitFor = (check: unit => bool, timeoutMs: int): Promise.t<bool> =>
  Promise.make((resolve, _reject) => {
    let started = Date.now()
    let rec tick = () =>
      if check() {
        resolve(true)
      } else if Date.now() - started > timeoutMs->Int.toFloat {
        resolve(false)
      } else {
        let _ = Window.setTimeout(tick, 25)
      }
    tick()
  })

describe("notification announcements", () => {
  testAsync("a toast is announced once, by its own live region", async t => {
    NotificationManager.clear()
    let container = Dom.createElement("div")
    Dom.appendChild(Dom.documentBody, container)
    let center = (await %raw(`import('../../src/components/NotificationCenter.bs.js')`))["make"]
    let root = ReactDOMClient.createRoot(container)
    ReactDOMClient.Root.render(root, React.createElement(center, Object.make()))
    await wait(50)

    NotificationManager.dispatch({
      id: "",
      importance: NotificationTypes.Error,
      context: NotificationTypes.Operation("audit_a11y"),
      message: "Something failed",
      details: None,
      action: None,
      duration: 8000,
      dismissible: true,
      createdAt: Date.now(),
    })
    let alertCount = () =>
      JsHelpers.from(Dom.querySelectorAll(container, "[role=\"alert\"]"))->Array.length
    let appeared = await waitFor(() => alertCount() == 1, 5000)

    switch Nullable.toOption(Dom.getElementById("viewer-notifications-container")) {
    | Some(host) =>
      t
      ->expect(Dom.getAttribute(host, "aria-live")->Nullable.toOption->Option.getOr(""))
      ->Expect.toBe("")
    | None => t->expect(false)->Expect.toBe(true)
    }
    t->expect(appeared)->Expect.toBe(true)
    t->expect(alertCount())->Expect.toBe(1)

    NotificationManager.clear()
    Dom.removeElement(container)
  })
})
