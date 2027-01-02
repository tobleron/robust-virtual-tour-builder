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
Detaching before attaching makes the attach idempotent, and destroy removes only
the pair it owns. */
/* A drag's release never reaches the panorama layer: pannellum stops it at the
document, measured with capture listeners (a click reaches the layer, a drag
stops at window and document). So the release is also observed on the document,
in the capture phase. That handler acts ONLY for a drag; a click is left to the
layer handler exactly as before, because letting the document handler take
clicks changed what a click meant during a project load and left the second load
with no canvas at all (viewer-mount:38, Expected 1 Received 0). */
let detachStageHandlers = (_element, _v): unit =>
  %raw(`(function(el, viewer){
    var prev = el.__vtbStageHandlers;
    if (prev) {
      el.removeEventListener("mousedown", prev.down);
      el.removeEventListener("mouseup", prev.up);
      if (prev.documentUp) document.removeEventListener("mouseup", prev.documentUp, true);
      if (prev.viewer && prev.viewer.__vtbStageHandlers === prev) {
        prev.viewer.__vtbStageHandlers = null;
      }
      el.__vtbStageHandlers = null;
    }
    if (viewer && viewer.__vtbStageHandlers) {
      var own = viewer.__vtbStageHandlers;
      if (own.element) {
        own.element.removeEventListener("mousedown", own.down);
        own.element.removeEventListener("mouseup", own.up);
        if (own.documentUp) document.removeEventListener("mouseup", own.documentUp, true);
        if (own.element.__vtbStageHandlers === own) {
          own.element.__vtbStageHandlers = null;
        }
      }
      viewer.__vtbStageHandlers = null;
    }
  })(_element, _v)`)

let registerStageHandlers = (_element, _v, _down, _up, _documentUp): unit =>
  %raw(`(function(el, viewer, downHandler, upHandler, documentUpHandler){
    var record = { element: el, down: downHandler, up: upHandler, documentUp: documentUpHandler, viewer: viewer };
    el.__vtbStageHandlers = record;
    viewer.__vtbStageHandlers = record;
    if (documentUpHandler) document.addEventListener("mouseup", documentUpHandler, true);
  })(_element, _v, _down, _up, _documentUp)`)

/* One viewer DOM per container. A second load creates a new viewer in the same
element, and pannellum appends its own container instead of replacing what is
already there, so the first load's canvas stayed behind and #panorama-a ended up
holding two. Whatever a previous viewer left in the container is removed first;
this is the same idempotence the stage handlers get below. */
let clearStaleViewerDom = (_id): unit =>
  %raw(`(function(containerId){
    var el = document.getElementById(containerId);
    if (!el || !el.children) return;
    /* Pannellum puts its own nodes straight into the target element:
       div.pnlm-render-container (holding the canvas), div.pnlm-ui, and in some
       versions a div.pnlm-container wrapper. Measured after a second load:
       two div.pnlm-render-container children, each with a canvas. Remove any
       direct child pannellum owns, plus a bare canvas, and leave anything the
       app itself put there alone. */
    var kids = Array.prototype.slice.call(el.children);
    for (var i = 0; i < kids.length; i++) {
      var node = kids[i];
      var cls = typeof node.className === "string" ? node.className : "";
      var isPannellum = node.tagName === "CANVAS" || cls === "pnlm-container" || cls.indexOf("pnlm-") === 0 || cls.indexOf("pnlm-") > 0;
      if (isPannellum && node.parentNode === el) el.removeChild(node);
    }
  })(_id)`)

/* What the context Pannellum just created can actually do.
   A context made before the GPU process is ready reports MAX_TEXTURE_SIZE 0,
   and Pannellum then refuses every panorama for the life of the page with "this
   panorama is too big for your device". The viewer never reports ready, so the
   teaser waits out its 30 seconds, the simulation never reaches its completion
   state, and a person sees an app that loaded and shows nothing. Measured on CI:
   `maximum supported size is 0px` at the load, and 8192 from a fresh context in
   the same page minutes later - the GPU was fine, this context was not.
   -1 means the question cannot be answered yet (no canvas, no context), which is
   not a failure and must not trigger a recreate. */
let viewerMaxTextureSize = (_id): int =>
  %raw(`(function(containerId){
    var record = function (size) {
      try {
        var h = window.__VTB_VIEWER_CONTEXT__ || (window.__VTB_VIEWER_CONTEXT__ = []);
        h.push({containerId: containerId, maxTextureSize: size, t: Date.now()});
        if (h.length > 50) h.shift();
      } catch (e) {}
      return size;
    };
    try {
      /* Test seam: a spec can hand the app a sequence of capability readings to
         prove the retry runs, which a real GPU cannot be asked to do on demand.
         Anything else takes the real reading. */
      var seq = window.__VTB_FORCE_MAX_TEXTURE_SEQUENCE__;
      if (Object.prototype.toString.call(seq) === '[object Array]' && seq.length > 0) {
        return record(seq.shift());
      }
      /* Every outcome is recorded, including the ones that cannot answer. An
         empty log said nothing about which case had happened; -1 with a reason
         says whether the canvas was not there yet, whether it had no context,
         or whether the context answered. */
      var el = document.getElementById(containerId);
      if (!el) return record(-1);
      var canvas = el.querySelector('canvas');
      if (!canvas) return record(-2);
      var gl = canvas.getContext('webgl2') || canvas.getContext('webgl') || canvas.getContext('experimental-webgl');
      if (!gl) return record(-3);
      var size = gl.getParameter(gl.MAX_TEXTURE_SIZE);
      return record(typeof size === 'number' ? size : -4);
    } catch (e) { return -1; }
  })(_id)`)

let initialize = (id, config) => {
  clearStaleViewerDom(id)
  let v = Pannellum.viewer(id, config)

  /* One bounded retry: drop a zero-capability context and make the viewer again.
     Bounded because a genuinely dead GPU must not spin, and logged by name both
     ways so the next red does not need the archaeology that found this. */
  let v = switch viewerMaxTextureSize(id) {
  | 0 =>
    Logger.warn(
      ~module_="ViewerAdapter",
      ~message="VIEWER_CONTEXT_ZERO_CAPABILITY",
      ~data=Some({"containerId": id, "action": "recreating the viewer once"}),
      (),
    )
    clearStaleViewerDom(id)
    let retried = Pannellum.viewer(id, config)
    switch viewerMaxTextureSize(id) {
    | 0 =>
      Logger.error(
        ~module_="ViewerAdapter",
        ~message="VIEWER_CONTEXT_STILL_ZERO",
        ~data=Some({"containerId": id, "note": "a second context reported MAX_TEXTURE_SIZE 0"}),
        (),
      )
    | size =>
      Logger.info(
        ~module_="ViewerAdapter",
        ~message="VIEWER_CONTEXT_RECOVERED",
        ~data=Some({"containerId": id, "maxTextureSize": size}),
        (),
      )
    }
    retried
  | _ => v
  }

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

    /* Set by the document handler when it has already dealt with a drag, so
    the layer handler does not act on the same release twice. */
    let dragHandled = ref(false)

    let releaseIsDrag = e => {
      switch lastDown.contents {
      | Some((x, y, t)) =>
        let clientX = e->Dom.clientX->Int.toFloat
        let clientY = e->Dom.clientY->Int.toFloat
        let diffX = Math.abs(clientX -. x)
        let diffY = Math.abs(clientY -. y)
        let diffT = Date.now() -. t
        !(diffX < 5.0 && diffY < 5.0 && diffT < 500.0)
      | None => false
      }
    }

    let handleUpBody = e => {
      if Viewer.isLoaded(v) {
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

    /* The layer sees clicks; the document sees drags. Each release is handled
    exactly once, by whichever one it reaches. */
    let handleUp = e =>
      if dragHandled.contents {
        dragHandled := false
      } else {
        handleUpBody(e)
      }

    let handleUpFromDocument = e =>
      if releaseIsDrag(e) {
        dragHandled := true
        handleUpBody(e)
      }

    detachStageHandlers(element, v)
    Dom.addEventListener(element, "mousedown", handleDown)
    Dom.addEventListener(element, "mouseup", handleUp)
    registerStageHandlers(element, v, handleDown, handleUp, handleUpFromDocument)
    /* A drag that is released near the stage edge lands on whatever is under
       the pointer there, not on the layer, so the layer's mouseup never fires
       and the release is lost - the session view is not recorded and a person
       who pans to the end of a room loses that view on the next scene change.
       The document sees every release; this handler acts only for a drag, so a
       click keeps going to the layer exactly as before. It was defined and
       never attached, which is why the edge case broke with the commit that
       split the two paths. */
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
      /* The listeners are the viewer's own business, so they go with it. The
         pool's registration and the armed cleanup timer do not: the load path
         destroys an instance it is about to replace, and clearing its slot there
         left the pool with no instance for the container that was about to
         become active - the viewer then never became ready and the page sat on
         "viewer_not_ready" until the test timed out. Those two stay at the sites
         that know the slot is finished, and docs/VIEWER-LIFECYCLE.md says so. */
      try {
        var w = window;
        var c = w.__VTB_DESTROY_COUNT__ || (w.__VTB_DESTROY_COUNT__ = { n: 0, last: '' });
        c.n = c.n + 1;
        c.last = (v.__vtbStageHandlers && v.__vtbStageHandlers.element && v.__vtbStageHandlers.element.id) || '';
      } catch (e) {}
      try {
        var own = v.__vtbStageHandlers;
        if (own) {
          if (own.element) {
            own.element.removeEventListener("mousedown", own.down);
            own.element.removeEventListener("mouseup", own.up);
            if (own.element.__vtbStageHandlers === own) own.element.__vtbStageHandlers = null;
          }
          if (own.documentUp) document.removeEventListener("mouseup", own.documentUp, true);
          v.__vtbStageHandlers = null;
        }
      } catch (e) {}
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
