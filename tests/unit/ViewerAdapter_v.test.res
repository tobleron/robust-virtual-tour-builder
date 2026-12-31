// @efficiency: infra-adapter
open Vitest
open ViewerAdapter

type expectation
@val external expectCall: 'a => expectation = "expect"
@send external toHaveBeenCalled: (expectation, unit) => unit = "toHaveBeenCalled"
@send external toHaveBeenCalledWith: (expectation, 'a) => unit = "toHaveBeenCalledWith"
@send external toHaveBeenCalledWith2: (expectation, 'a, 'b) => unit = "toHaveBeenCalledWith"
@send external toHaveBeenCalledWith4: (expectation, 'a, 'b, 'c, 'd) => unit = "toHaveBeenCalledWith"
@send
external toHaveBeenCalledWith5: (expectation, 'a, 'b, 'c, 'd, 'e) => unit = "toHaveBeenCalledWith"

type mockFn
@send external mockReturnValue: (mockFn, 'a) => unit = "mockReturnValue"

describe("ViewerAdapter", () => {
  let mockViewer = Obj.magic({
    "getPitch": %raw(`vi.fn().mockReturnValue(10.0)`),
    "getYaw": %raw(`vi.fn().mockReturnValue(20.0)`),
    "getHfov": %raw(`vi.fn().mockReturnValue(90.0)`),
    "setPitch": %raw(`vi.fn()`),
    "setYaw": %raw(`vi.fn()`),
    "setHfov": %raw(`vi.fn()`),
    "addHotSpot": %raw(`vi.fn()`),
    "removeHotSpot": %raw(`vi.fn()`),
    "getScene": %raw(`vi.fn().mockReturnValue("scene-1")`),
    "loadScene": %raw(`vi.fn()`),
    "destroy": %raw(`vi.fn()`),
    "on": %raw(`vi.fn()`),
    "isLoaded": %raw(`vi.fn().mockReturnValue(true)`),
    "_sceneId": "initial-id",
    "_isLoaded": false,
  })

  beforeEach(() => {
    let _ = %raw(`vi.clearAllMocks()`)

    // Mock global pannellum object
    let _ = %raw(`
      globalThis.pannellum = {
        viewer: vi.fn(() => mockViewer)
      }
    `)
  })

  test("initialize should call Pannellum.viewer", _t => {
    let config = {"autoLoad": true}
    let _ = initialize("container-id", config)

    let viewerFn = %raw(`globalThis.pannellum.viewer`)
    expectCall(viewerFn)->toHaveBeenCalledWith2("container-id", config)
  })

  test("getters should proxy to viewer instance", t => {
    t->expect(getPitch(mockViewer))->Expect.toBe(10.0)
    t->expect(getYaw(mockViewer))->Expect.toBe(20.0)
    t->expect(getHfov(mockViewer))->Expect.toBe(90.0)

    t->expect(getScene(mockViewer))->Expect.toBe("scene-1")
  })

  test("setters should proxy to viewer instance", _t => {
    setPitch(mockViewer, 5.0, true)
    expectCall(mockViewer["setPitch"])->toHaveBeenCalledWith2(5.0, true)

    setYaw(mockViewer, 15.0, false)
    expectCall(mockViewer["setYaw"])->toHaveBeenCalledWith2(15.0, false)

    setHfov(mockViewer, 100.0, true)
    expectCall(mockViewer["setHfov"])->toHaveBeenCalledWith2(100.0, true)
  })

  test("loadScene should use defaults if optional args are missing", _t => {
    loadScene(mockViewer, "new-scene", ())

    // Default pitch/yaw/hfov from getters: 10.0, 20.0, 90.0
    expectCall(mockViewer["loadScene"])->toHaveBeenCalledWith4("new-scene", 10.0, 20.0, 90.0)
  })

  test("loadScene should use provided args", _t => {
    loadScene(mockViewer, "new-scene", ~pitch=30.0, ~yaw=40.0, ~hfov=110.0, ())

    expectCall(mockViewer["loadScene"])->toHaveBeenCalledWith4("new-scene", 30.0, 40.0, 110.0)
  })

  test("setMetaData and getMetaData should handle custom properties", t => {
    setMetaData(mockViewer, "sceneId", "custom-scene")
    t->expect(getMetaData(mockViewer, "sceneId"))->Expect.toBe(Some(Obj.magic("custom-scene")))

    setMetaData(mockViewer, "isLoaded", true)
    t->expect(getMetaData(mockViewer, "isLoaded"))->Expect.toBe(Some(Obj.magic(true)))

    t->expect(getMetaData(mockViewer, "unknown"))->Expect.toBe(None)
  })

  test("destroy should handle errors gracefully", t => {
    mockViewer["destroy"] = %raw(`vi.fn(() => { throw new Error("fail") })`)

    // Should not throw
    destroy(mockViewer)

    expectCall(mockViewer["destroy"])->toHaveBeenCalled()
    t->expect(true)->Expect.toBe(true)
  })
})

/* The stage handlers are the part of the adapter with a history: initialize()
runs more than once for a single load, the container element is reused, and
attaching on every call stacked a new pair each time - one mouseup then ran
three handlers, whose viewers were not the one on screen, and each wrote its
own - zero - camera into the session view. These tests pin what the adapter
promises: one pair per container, the pair belongs to the viewer that is on
screen, the stale viewer's DOM goes, and destroy takes only its own pair. */
type fakeViewer

let makeFakeViewer = (): fakeViewer =>
  Obj.magic({
    "getPitch": %raw(`vi.fn().mockReturnValue(10.0)`),
    "getYaw": %raw(`vi.fn().mockReturnValue(20.0)`),
    "getHfov": %raw(`vi.fn().mockReturnValue(90.0)`),
    "setPitch": %raw(`vi.fn()`),
    "setYaw": %raw(`vi.fn()`),
    "setHfov": %raw(`vi.fn()`),
    "addHotSpot": %raw(`vi.fn()`),
    "removeHotSpot": %raw(`vi.fn()`),
    "getScene": %raw(`vi.fn().mockReturnValue("scene-1")`),
    "loadScene": %raw(`vi.fn()`),
    "destroy": %raw(`vi.fn()`),
    "on": %raw(`vi.fn()`),
    "isLoaded": %raw(`vi.fn().mockReturnValue(true)`),
    "mouseEventToCoords": %raw(`vi.fn().mockReturnValue([0.1, 0.2])`),
    "_sceneId": "scene-a",
    "_isLoaded": true,
  })

let makeContainer = (id): Obj.t =>
  Obj.magic(%raw(`function(id){
    var el = document.createElement("div");
    el.id = id;
    document.body.appendChild(el);
    return el;
  }`)(id))

/* Two viewers, handed out in order, so the second initialize() gets a viewer
that is not the one the first pair was registered for. */
let installViewers = (first: fakeViewer, second: fakeViewer) => {
  let _ = %raw(`function(a, b){
    var n = 0;
    globalThis.pannellum = { viewer: function(){ n = n + 1; return n === 1 ? a : b; } };
  }`)(first, second)
}

let dispatchMouse = (el: Obj.t, kind: string, x: float, y: float) => {
  let _ = %raw(`function(el, kind, x, y){
    el.dispatchEvent(new MouseEvent(kind, { bubbles: true, cancelable: true, clientX: x, clientY: y }));
  }`)(el, kind, x, y)
}

let hasStageRecord = (el: Obj.t): bool =>
  %raw(`function(el){ return !!el.__vtbStageHandlers; }`)(el)

let stageRecordBelongsTo = (el: Obj.t, v: fakeViewer): bool =>
  %raw(`function(el, v){ return !!el.__vtbStageHandlers && el.__vtbStageHandlers.viewer === v; }`)(el, v)

let watchStageClicks = () => {
  let _ = %raw(`function(){
    if (globalThis.__vtbClickWatcher) return;
    globalThis.__vtbClickWatcher = true;
    globalThis.__vtbClicks = 0;
    document.addEventListener("viewer-click", function(){ globalThis.__vtbClicks = globalThis.__vtbClicks + 1; });
  }`)()
}

let resetStageClicks = () => {
  let _ = %raw(`function(){ globalThis.__vtbClicks = 0; }`)()
}

let stageClicksSeen = (): int => %raw(`function(){ return globalThis.__vtbClicks || 0; }`)()

let destroyCalls = (v: fakeViewer): int => %raw(`function(v){ return v.destroy.mock.calls.length; }`)(v)

let childCount = (el: Obj.t): int => %raw(`function(el){ return el.children.length; }`)(el)

let childClass = (el: Obj.t, i: int): string =>
  %raw(`function(el, i){ var n = el.children[i]; return n ? (n.className || "") : ""; }`)(el, i)

describe("ViewerAdapter stage handlers", () => {
  test("a second initialize leaves one handler pair, owned by the viewer on screen", t => {
    watchStageClicks()
    resetStageClicks()
    let el = makeContainer("vtb-stage-idempotent")
    let first = makeFakeViewer()
    let second = makeFakeViewer()
    installViewers(first, second)

    let _ = initialize("vtb-stage-idempotent", {"autoLoad": true})
    let _ = initialize("vtb-stage-idempotent", {"autoLoad": true})

    t->expect(hasStageRecord(el))->Expect.toBe(true)
    t->expect(stageRecordBelongsTo(el, second))->Expect.toBe(true)

    dispatchMouse(el, "mousedown", 100.0, 100.0)
    dispatchMouse(el, "mouseup", 101.0, 100.0)

    t->expect(stageClicksSeen())->Expect.toBe(1)
  })

  test("clearStaleViewerDom removes what pannellum left and keeps the app's own node", t => {
    let el = makeContainer("vtb-stage-stale")
    let _ = %raw(`function(el){
      function add(tag, cls){ var n = document.createElement(tag); if (cls) n.className = cls; el.appendChild(n); }
      add("canvas", "");
      add("div", "pnlm-render-container");
      add("div", "pnlm-ui");
      add("div", "app-owned");
    }`)(el)
    t->expect(childCount(el))->Expect.toBe(4)

    clearStaleViewerDom("vtb-stage-stale")

    t->expect(childCount(el))->Expect.toBe(1)
    t->expect(childClass(el, 0))->Expect.toBe("app-owned")
  })

  test("destroy removes its own pair once, and a later release dispatches nothing", t => {
    watchStageClicks()
    resetStageClicks()
    let el = makeContainer("vtb-stage-destroy")
    let v = makeFakeViewer()
    installViewers(v, v)

    let live = initialize("vtb-stage-destroy", {"autoLoad": true})
    destroy(live)
    t->expect(hasStageRecord(el))->Expect.toBe(false)

    destroy(live)
    t->expect(destroyCalls(v))->Expect.toBe(1)

    dispatchMouse(el, "mousedown", 50.0, 50.0)
    dispatchMouse(el, "mouseup", 50.0, 50.0)
    t->expect(stageClicksSeen())->Expect.toBe(0)
  })
})
