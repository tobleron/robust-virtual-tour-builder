// tests/unit/NotificationAnnouncement_v.test.res
// The toast container was a live region and every toast inside it was one too,
// so a screen reader could announce the same message twice.

open Vitest
open ReBindings

let wait = (ms: int): Promise.t<unit> =>
  Promise.make((resolve, _reject) => {
    let _ = Window.setTimeout(() => resolve(), ms)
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
    await wait(100)

    switch Nullable.toOption(Dom.getElementById("viewer-notifications-container")) {
    | Some(host) =>
      t
      ->expect(Dom.getAttribute(host, "aria-live")->Nullable.toOption->Option.getOr(""))
      ->Expect.toBe("")
      t
      ->expect(JsHelpers.from(Dom.querySelectorAll(container, "[role=\"alert\"]"))->Array.length)
      ->Expect.toBe(1)
    | None => t->expect(false)->Expect.toBe(true)
    }

    NotificationManager.clear()
    Dom.removeElement(container)
  })
})
