open Vitest
open ReBindings
open Types

// The hotspot action menu is only mounted when EventBus.OpenHotspotMenu is
// dispatched, and nothing in the app dispatched it until the hover wiring in
// ReactHotspotLayer was restored. These pin that wiring: a hover schedules the
// open after the delay, and leaving before the delay cancels it.
describe("HotspotMenuOpen", _ => {
  let wait = ms =>
    Promise.make((resolve, _) => {
      let _ = Window.setTimeout(() => resolve(), ms)
    })

  let hotspot: hotspot = {
    linkId: "test-link",
    yaw: 0.0,
    pitch: 0.0,
    target: "s2",
    targetSceneId: None,
    targetYaw: None,
    targetPitch: None,
    targetHfov: None,
    startYaw: None,
    startPitch: None,
    startHfov: None,
    viewFrame: None,
    waypoints: None,
    displayPitch: None,
    transition: None,
    duration: None,
    isAutoForward: None,
    sequenceOrder: None,
  }

  let mountAnchor = () => {
    let _ = %raw(`(function () {
      const d = document.createElement('div');
      d.id = 'hs-react-test-link';
      document.body.appendChild(d);
    })()`)
    ()
  }

  let unmountAnchor = () => {
    let _ = %raw(`(function () {
      const d = document.getElementById('hs-react-test-link');
      if (d && d.parentNode) d.parentNode.removeChild(d);
    })()`)
    ()
  }

  let countOpens = () => {
    let opens = ref(0)
    let unsubscribe = EventBus.subscribe(evt =>
      switch evt {
      | EventBus.OpenHotspotMenu(_) => opens := opens.contents + 1
      | _ => ()
      }
    )
    (opens, unsubscribe)
  }

  testAsync("a hover schedules the menu open after the delay", async t => {
    mountAnchor()
    let (opens, unsubscribe) = countOpens()

    ReactHotspotLayer.scheduleHotspotMenuOpen(
      ~elementId="hs-react-test-link",
      ~hotspot,
      ~index=0,
    )
    await wait(1200)

    t->expect(opens.contents)->Expect.toBe(1)
    unsubscribe()
    unmountAnchor()
  })

  testAsync("leaving before the delay cancels the open", async t => {
    mountAnchor()
    let (opens, unsubscribe) = countOpens()

    ReactHotspotLayer.scheduleHotspotMenuOpen(
      ~elementId="hs-react-test-link",
      ~hotspot,
      ~index=0,
    )
    ReactHotspotLayer.cancelHotspotMenuOpen()
    await wait(1200)

    t->expect(opens.contents)->Expect.toBe(0)
    unsubscribe()
    unmountAnchor()
  })
})
