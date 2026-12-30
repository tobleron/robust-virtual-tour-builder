/* src/systems/Viewer/ViewerAdapter.res */
open ReBindings

type t = Viewer.t
type customViewerProps
external asCustom: Viewer.t => customViewerProps = "%identity"
external identity: 'a => 'b = "%identity"
external asAny: 'a => {..} = "%identity"

@get @return(nullable) external getSceneId: customViewerProps => option<string> = "_sceneId"
@set external setSceneId: (customViewerProps, string) => unit = "_sceneId"

@get @return(nullable) external getIsLoaded: customViewerProps => option<bool> = "_isLoaded"
@set external setIsLoaded: (customViewerProps, bool) => unit = "_isLoaded"

let name = "Pannellum"

/* Where the editor left a scene's camera is UI runtime state, keyed by scene id.
It is recorded from the viewer's own scene id so it cannot land on the wrong
scene, and it lives only in ViewerState: nothing on this path is serialised into
a project, an autosave payload, or anything the server stores. */
let recordSessionView = (v, yaw, pitch) =>
  ViewerState.recordSessionView(getSceneId(asCustom(v))->Option.getOr(""), yaw, pitch)

/* Exactly one pair of stage handlers per container, and that pair belongs to
the viewer it was created for. initialize() runs more than once for a load and
the container element is reused, so attaching handlers on every call stacked a
new pair each time: one mouseup then ran three handlers, whose viewers were not
the one on screen, and each wrote its own - zero - camera into the session view.

The press is observed on the container, but the RELEASE is observed on the
document in the capture phase. Pannellum stops a drag's mouseup at the document,
so it never reaches the panorama layer: measured on a drag, mouseup reached
window and document and stopped there, while a click reached the layer. A
layer-level release handler therefore never ran for the gesture that matters. */
let attachDocumentMouseUp = (_handler): unit =>
  %raw(`(function(handler){
    document.addEventListener("mouseup", handler, true);
  })(_handler)`)

let detachDocumentMouseUp = (_handler): unit =>
  %raw(`(function(handler){
    document.removeEventListener("mouseup", handler, true);
  })(_handler)`)

let detachStageHandlers = (_element, _v): unit =>
  %raw(`(function(el, viewer){
    var prev = el.__vtbStageHandlers;
    if (prev) {
      el.removeEventListener("mousedown", prev.down);
      document.removeEventListener("mouseup", prev.up, true);
      if (prev.viewer && prev.viewer.__vtbStageHandlers === prev) {
        prev.viewer.__vtbStageHandlers = null;
      }
      el.__vtbStageHandlers = null;
    }
    if (viewer && viewer.__vtbStageHandlers) {
      var own = viewer.__vtbStageHandlers;
      if (own.element) {
        own.element.removeEventListener("mousedown", own.down);
        document.removeEventListener("mouseup", own.up, true);
        if (own.element.__vtbStageHandlers === own) {
          own.element.__vtbStageHandlers = null;
        }
      }
      viewer.__vtbStageHandlers = null;
    }
  })(_element, _v)`)

let registerStageHandlers = (_element, _v, _down, _up): unit =>
  %raw(`(function(el, viewer, downHandler, upHandler){
    var record = { element: el, down: downHandler, up: upHandler, viewer: viewer };
    el.__vtbStageHandlers = record;
    viewer.__vtbStageHandlers = record;
  })(_element, _v, _down, _up)`)

/* One viewer DOM per container. A second load creates a new viewer in the same
element, and pannellum writes its own nodes straight into that element instead
of replacing what is there, so the first load's render container and canvas
stayed behind and #panorama-a ended up holding two. Measured after a second
load: two div.pnlm-render-container children, each with a canvas. Whatever
pannellum owns is removed first; anything the app put there is left alone. */
let clearStaleViewerDom = (_id): unit =>
  %raw(`(function(containerId){
    var el = document.getElementById(containerId);
    if (!el || !el.children) return;
    var kids = Array.prototype.slice.call(el.children);
    for (var i = 0; i < kids.length; i++) {
      var node = kids[i];
      var cls = typeof node.className === "string" ? node.className : "";
      var isPannellum = node.tagName === "CANVAS" || cls === "pnlm-container" || cls.indexOf("pnlm-") === 0 || cls.indexOf("pnlm-") > 0;
      if (isPannellum && node.parentNode === el) el.removeChild(node);
    }
  })(_id)`)

let initialize = (id, config) => {
  clearStaleViewerDom(id)
  let v = Pannellum.viewer(id, config)

  let lastDown = ref(None)

  let elOpt = Dom.getElementById(id)
  switch Nullable.toOption(elOpt) {
  | Some(element) =>
    let handleDown = e => {
      let clientX = e->Dom.clientX->Int.toFloat
      let clientY = e->Dom.clientY->Int.toFloat
      lastDown := Some((clientX, clientY, Date.now()))
      // A press always precedes a real click, so it clears any stale flag.
      ViewerState.state := {...ViewerState.state.contents, ignoreNextStageClick: false}
    }

    let handleUp = e => {
      /* The document sees every release, including ones on pannellum's own
      controls and on hotspot markers, which used to stop at the layer. Those
      are not stage gestures: leave them alone and let the drag press expire. */
      let onStageUi = %raw(`(function(target){
        try {
          if (!target || !target.closest) return false;
          return !!target.closest(".pnlm-hotspot, .pnlm-controls-container, .pnlm-load-box, [role=dialog]");
        } catch (err) { return false; }
      })(e.target)`)
      if onStageUi {
        lastDown := None
      } else if Viewer.isLoaded(v) {
        let clientX = e->Dom.clientX->Int.toFloat
        let clientY = e->Dom.clientY->Int.toFloat

        switch lastDown.contents {
        | Some((x, y, t)) =>
          let diffX = Math.abs(clientX -. x)
          let diffY = Math.abs(clientY -. y)
          let diffT = Date.now() -. t

          if diffX < 5.0 && diffY < 5.0 && diffT < 500.0 {
            let asEvent: Dom.event => Viewer.mouseEvent = %raw(`function(e) { return { clientX: e.clientX, clientY: e.clientY }; }`)
            let coords = Viewer.mouseEventToCoords(v, asEvent(e))

            let p = Belt.Array.get(coords, 0)->Option.getOr(0.0)
            let y = Belt.Array.get(coords, 1)->Option.getOr(0.0)

            let cp = Viewer.getPitch(v)
            let cy = Viewer.getYaw(v)
            let hf = Viewer.getHfov(v)

            let dispatchEvent: (float, float, float, float, float, float, float) => unit = %raw(`
                    function(p, y, cp, cy, hf, clientX, clientY) {
                      window.document.dispatchEvent(new CustomEvent("viewer-click", {
                        detail: {
                          pitch: p,
                          yaw: y,
                          camPitch: cp,
                          camYaw: cy,
                          camHfov: hf,
                          clientX: clientX,
                          clientY: clientY
                        }
                      }));
                    }
                  `)
            dispatchEvent(p, y, cp, cy, hf, clientX, clientY)

            Logger.debug(~module_="ViewerSystem", ~message="VIEWER_CLICK_DISPATCHED", ())
          } else {
            // The pointer moved or the press was held: this is a drag, not a
            // click. The browser still fires a click at mouseup, and in link
            // mode that click used to place a link and leave the mode, which
            // made the edge-pan gesture throw the user out of it.
            ViewerState.state := {...ViewerState.state.contents, ignoreNextStageClick: true}
            /* The drag ends here, so the mirror is written here too: the
            throttled write in InputSystem can be up to 250ms behind, and the
            mirror has to equal the camera at the moment the pointer is released. */
            let finalYaw = Viewer.getYaw(v)
            let finalPitch = Viewer.getPitch(v)
            /* The session view is recorded here, once, at the moment the drag
            ends. The verifier sampled the camera every 50ms after mouseup and it
            was already settled - 48 identical samples, the camera finished moving
            before the first one - so a settle poll buys nothing and a poll that
            never fires stores nothing at all. One writer, called once, from the
            camera as it is at release. */
            recordSessionView(v, finalYaw, finalPitch)
            let _ = AppContext.getBridgeState()
            AppContext.getBridgeDispatch()(
              Actions.UpdateViewMirror(finalYaw, finalPitch),
            )
          }
        | None => ()
        }
      }
      lastDown := None
    }

    detachStageHandlers(element, v)
    Dom.addEventListener(element, "mousedown", handleDown)
    attachDocumentMouseUp(handleUp)
    registerStageHandlers(element, v, handleDown, handleUp)
  | None => Logger.warn(~module_="ViewerSystem", ~message="CONTAINER_NOT_FOUND_FOR_EVENTS", ())
  }

  v
}
let initializeViewer = initialize

let destroy = v => {
  let logDestroyWarning = e => {
    let errorMessage = switch JsExn.message(e) {
    | Some(message) => message
    | None => "Unknown destroy error"
    }
    Logger.warn(
      ~module_="ViewerSystem",
      ~message="PANNELLUM_DESTROY_ERROR_CAUGHT",
      ~data=Some({"error": errorMessage}),
      (),
    )
  }
  let _ = %raw(`
    (v, logDestroyWarning) => {
      if (!v) return;
      if (v.__destroyed) return;
      v.__destroyed = true;
      try {
        if (v.destroy) {
          v.destroy();
        }
      } catch(e) {
        logDestroyWarning(e);
      }

      try {
        var stage = v.__vtbStageHandlers;
        if (stage && stage.element) {
          stage.element.removeEventListener("mousedown", stage.down);
          stage.element.removeEventListener("mouseup", stage.up);
          if (stage.element.__vtbStageHandlers === stage) {
            stage.element.__vtbStageHandlers = null;
          }
        }
        v.__vtbStageHandlers = null;
      } catch(e) {}

      try {
        v._sceneId = null;
        v._isLoaded = null;
      } catch(e) {}
    }
  `)(v, logDestroyWarning)
}

let getPitch = v => Viewer.getPitch(v)
let getYaw = v => Viewer.getYaw(v)
let getHfov = v => Viewer.getHfov(v)
let setPitch = (v, p, a) => Viewer.setPitch(v, p, a)
let setYaw = (v, y, a) => Viewer.setYaw(v, y, a)
let setHfov = (v, h, a) => Viewer.setHfov(v, h, a)
let setView = (v, ~pitch=?, ~yaw=?, ~hfov=?, ~animated=false, ()) => {
  pitch->Option.forEach(p => Viewer.setPitch(v, p, animated))
  yaw->Option.forEach(y => Viewer.setYaw(v, y, animated))
  hfov->Option.forEach(h => Viewer.setHfov(v, h, animated))
}
let addHotSpot = (v, config) => Viewer.addHotSpot(v, config)
let removeHotSpot = (v, id) => Viewer.removeHotSpot(v, id)
let getScene = v => Viewer.getScene(v)
let loadScene = (v, sceneId, ~pitch=?, ~yaw=?, ~hfov=?, ()) => {
  let p = pitch->Option.getOr(Viewer.getPitch(v))
  let y = yaw->Option.getOr(Viewer.getYaw(v))
  let h = hfov->Option.getOr(Viewer.getHfov(v))
  Viewer.loadScene(v, sceneId, p, y, h)
}
let addScene = (v, id, config) => Viewer.addScene(v, id, config)
let on = (v, ev, cb) => Viewer.on(v, ev, cb)
let isLoaded = v => Viewer.isLoaded(v)
let setMetaData = (v, key, value) => {
  let c = asCustom(v)
  if key == "sceneId" {
    setSceneId(c, identity(value))
  } else if key == "isLoaded" {
    setIsLoaded(c, identity(value))
  }
}
let getMetaData = (v, key) => {
  let c = asCustom(v)
  if key == "sceneId" {
    Some(identity(getSceneId(c)))
  } else if key == "isLoaded" {
    Some(identity(getIsLoaded(c)))
  } else {
    None
  }
}
