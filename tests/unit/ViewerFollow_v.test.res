open Vitest

describe("ViewerFollow", () => {
  let getState = () => AppStateBridge.getState()
  test("updateFollowLoop should stop if followLoopActive is false", t => {
    ViewerState.state := {...ViewerState.state.contents, followLoopActive: false}

    // Setup mock DOM to avoid crashes on getElementById
    let _ = %raw(`
      (function(){ document.body.innerHTML = '<div id="processing-ui" class="hidden"></div>' })()
    `)

    ViewerSystem.Follow.updateFollowLoop(~getState)

    t->expect(ViewerState.state.contents.followLoopActive)->Expect.toBe(false)
  })

  test("updateFollowLoop should stop if no viewer", t => {
    ViewerState.state := {...ViewerState.state.contents, followLoopActive: true}
    ViewerSystem.Pool.clearInstance("panorama-a")

    // State with no linking and no hotspots
    let mockState = {
      ...State.initialState,
      isLinking: false,
    }
    AppStateBridge.updateState(mockState)

    ViewerSystem.Follow.updateFollowLoop(~getState)

    t->expect(ViewerState.state.contents.followLoopActive)->Expect.toBe(false)
  })

  testAsync("updateFollowLoop should not move the camera before a stage click sets the centre", async t => {
    // Link mode opens with no centre: the follow loop must stay inert, or the
    // camera pans on its own the moment the mode is entered.
    ViewerState.state := {
        ...ViewerState.state.contents,
        followLoopActive: true,
        mouseXNorm: 0.8,
        mouseYNorm: 0.0,
        linkingStartPoint: Nullable.null,
      }

    let mockState = {
      ...State.initialState,
      isLinking: true,
    }
    AppStateBridge.updateState(mockState)

    let yawValue = ref(0.0)
    let mockViewer = Obj.magic({
      "getYaw": () => yawValue.contents,
      "getPitch": () => 0.0,
      "setYaw": (v, _rel) => yawValue := v,
      "setPitch": (_v, _rel) => (),
    })
    ViewerSystem.Pool.registerInstance("panorama-a", mockViewer)

    let _ = %raw(`
      (function(){ document.body.innerHTML = '<div id="processing-ui" class="hidden"></div>' })()
    `)
    let _ = %raw(`
      (function() {
        global.capturedRaf = null;
        window.requestAnimationFrame = (cb) => { global.capturedRaf = cb; return 1; };
      })()
    `)

    ViewerSystem.Follow.updateFollowLoop(~getState)

    t->expect(yawValue.contents)->Expect.toBe(0.0)
    let _ = %raw(`window.requestAnimationFrame = require('node:timers').setTimeout`)
  })

  testAsync("updateFollowLoop should apply movement when linking with a centre", async t => {
    // Setup state for linking
    ViewerState.state := {
        ...ViewerState.state.contents,
        followLoopActive: true,
        mouseXNorm: 0.8, // Outside 0.5 deadzone
        mouseYNorm: 0.0, // Inside deadzone
        // A stage click sets the centre; the mouse far from it is an edge-pan.
        linkingStartPoint: Nullable.make({"x": 100.0, "y": 100.0}),
        lastMouseEvent: Nullable.make(%raw("({clientX: 600, clientY: 100})")),
      }

    let mockState = {
      ...State.initialState,
      isLinking: true,
    }
    AppStateBridge.updateState(mockState)

    // Mock Viewer
    let yawValue = ref(0.0)
    let pitchValue = ref(0.0)

    let mockViewer = Obj.magic({
      "getYaw": () => yawValue.contents,
      "getPitch": () => pitchValue.contents,
      "setYaw": (v, _rel) => yawValue := v,
      "setPitch": (v, _rel) => pitchValue := v,
    })
    ViewerSystem.Pool.registerInstance("panorama-a", mockViewer)

    // Mock DOM
    let _ = %raw(`
      (function(){ document.body.innerHTML = '<div id="processing-ui" class="hidden"></div>' })()
    `)

    // We need to prevent requestAnimationFrame from looping infinitely in test
    let _ = %raw(`
      (function() {
        global.capturedRaf = null;
        window.requestAnimationFrame = (cb) => {
          global.capturedRaf = cb;
          return 1;
        };
      })()
    `)

    ViewerSystem.Follow.updateFollowLoop(~getState)

    // It should have called setYaw because mouseXNorm is 0.8
    let expectedYaw = ViewerLogic.getEdgePower(0.8, 0.35) *. 2.0
    t->expect(yawValue.contents > 0.0)->Expect.toBe(true)
    t->expect(Math.abs(yawValue.contents -. expectedYaw) < 0.001)->Expect.toBe(true)
    t->expect(pitchValue.contents)->Expect.toBe(0.0)

    // Cleanup
    let _ = %raw(`window.requestAnimationFrame = require('node:timers').setTimeout`)
  })
})
