// tests/unit/ModalFocusRestore_v.test.res
// Closing a dialog left focus on the page body, so a keyboard user had to find
// their place again. Focus now returns to the control that opened the dialog.

open Vitest
open ReBindings

let wait = (ms: int): Promise.t<unit> =>
  Promise.make((resolve, _reject) => {
    let _ = Window.setTimeout(() => resolve(), ms)
  })

let isActiveElement = (el: Dom.element): bool =>
  %raw(`function(e){ return document.activeElement === e; }`)(el)

describe("modal focus", () => {
  testAsync("focus returns to the control that opened the dialog", async t => {
    let container = Dom.createElement("div")
    Dom.appendChild(Dom.documentBody, container)
    let trigger = Dom.createElement("button")
    Dom.appendChild(Dom.documentBody, trigger)
    Dom.focus(trigger)

    let modal = (await %raw(`import('../../src/components/ModalContext.bs.js')`))["make"]
    let root = ReactDOMClient.createRoot(container)
    ReactDOMClient.Root.render(root, React.createElement(modal, Object.make()))
    await wait(50)

    EventBus.dispatch(
      ShowModal({
        title: "Test dialog",
        description: None,
        content: None,
        icon: None,
        buttons: [
          {
            label: "OK",
            class_: "",
            onClick: () => (),
            autoClose: Some(true), disabled: None,
          },
        ],
        allowClose: Some(true),
        onClose: None,
        className: None,
      }),
    )
    await wait(150)

    EventBus.dispatch(CloseModal)
    await wait(150)

    t->expect(isActiveElement(trigger))->Expect.toBe(true)

    Dom.removeElement(container)
    Dom.removeElement(trigger)
  })
})
