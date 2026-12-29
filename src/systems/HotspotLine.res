/* src/systems/HotspotLine.res - Consolidated Hotspot Line System */

open ReBindings
open Types

// --- RE-EXPORT LOGIC MODULES ---
module Logic = HotspotLineLogic.Logic
module Utils = HotspotLineLogic.Utils

// --- TYPES ---
type customViewerProps = HotspotLineLogic.customViewerProps

// --- FACADE ---

let getScreenCoords = (v, p, y, rect) => {
  let cam = Logic.getCamState(v, rect)
  ProjectionMath.getScreenCoords(cam, p, y, rect)
}

let updateSimulationArrow = (
  v,
  sp,
  sy,
  ep,
  ey,
  prog,
  ~opacity=?,
  ~waypoints=?,
  ~colorOverride=?,
  ~preComputedSegments=?,
  ~preComputedTotalDistance=?,
  ~id="sim_arrow",
  (),
) => {
  let svgOpt = Dom.getElementById("viewer-hotspot-lines")
  switch Nullable.toOption(svgOpt) {
  | Some(svg) =>
    let rect = Dom.getBoundingClientRect(svg)
    if rect.width > 0.0 {
      let cam = Logic.getCamState(v, rect)
      Logic.updateSimulationArrow(
        cam,
        sp,
        sy,
        ep,
        ey,
        prog,
        rect,
        ~opacity?,
        ~waypoints?,
        ~colorOverride?,
        ~preComputedSegments?,
        ~preComputedTotalDistance?,
        ~id,
        (),
      )
    }
  | _ => ()
  }
}

external asCustom: Viewer.t => customViewerProps = "%identity"

/* What the last draw was made from. The drawing runs every animation frame while
a scene has hotspots, so without this it rewrites every attribute of every line
each frame - about 85 writes a frame on a four-link scene - for a picture that has
not changed. */
let lastDrawKey: ref<option<(float, float, float, float, float, string, int, option<(int, int)>, bool)>> = ref(
  None,
)

let clearLines = () => {
  Belt.MutableSet.String.forEach(Utils.lastFrameIds.contents, id => SvgManager.hide(id))
  Utils.lastFrameIds := Belt.MutableSet.String.make()
  lastDrawKey := None
}

let updateLines = (viewer, state: Types.state, ~mouseEvent: option<Dom.event>=?, ()) => {
  let svgOpt = Dom.getElementById("viewer-hotspot-lines")
  switch Nullable.toOption(svgOpt) {
  | Some(svg) =>
    if !Logic.isViewerValid(viewer) {
      clearLines()
    } else {
      let currentFrameIds = Belt.MutableSet.String.make()
      let rect = Dom.getBoundingClientRect(svg)
      if rect.width > 0.0 && state.activeIndex >= 0 {
        let cam = Logic.getCamState(viewer, rect)
        let viewerSceneId = asCustom(viewer).sceneId
        let scenes = SceneInventory.getActiveScenes(state.inventory, state.sceneOrder)
        let activeScene = Belt.Array.get(scenes, state.activeIndex)
        let sceneToRender = switch activeScene {
        | Some(activeS) if activeS.id == viewerSceneId => Some(activeS)
        | _ => None
        }

        switch sceneToRender {
        | Some(currentScene) => {
            let arrivalFor = (h: Types.hotspot) =>
              switch h.targetSceneId {
              | Some(id) =>
                switch scenes->Belt.Array.getIndexBy(s => s.id == id) {
                | Some(targetIndex) =>
                  switch Belt.Array.get(scenes, targetIndex) {
                  | Some(target) =>
                    HotspotLineUtils.nonReturnArrivalYawPitch(target)->Option.map(((ay, ap)) => {
                      PathInterpolation.yaw: ay,
                      pitch: ap,
                    })
                  | None => None
                  }
                | None => None
                }
              | None => None
              }
            let mouseKey = switch (state.linkDraft, mouseEvent) {
            | (Some(_), Some(e)) => Some((Dom.clientX(e), Dom.clientY(e)))
            | _ => None
            }
            let drawKey = (
              cam.yaw,
              cam.pitch,
              cam.hfov,
              rect.width,
              rect.height,
              viewerSceneId,
              Belt.Array.length(currentScene.hotspots),
              mouseKey,
              state.isLinking,
            )
            if lastDrawKey.contents != Some(drawKey) {
              lastDrawKey := Some(drawKey)
              Logic.drawPersistentLines(
                cam,
                rect,
                currentScene.hotspots,
                currentFrameIds,
                state.simulation.status,
                ~arrivalFor,
                (),
              )
              if state.isLinking {
                switch state.linkDraft {
                | Some(draft) =>
                  Logic.drawLinkingDraft(viewer, cam, rect, draft, mouseEvent, currentFrameIds)
                | None => ()
                }
              }
              Belt.MutableSet.String.forEach(Utils.lastFrameIds.contents, id => {
                if !Belt.MutableSet.String.has(currentFrameIds, id) {
                  SvgManager.hide(id)
                }
              })
              Utils.lastFrameIds := currentFrameIds
            }
          }
        | None => clearLines()
        }
      } else {
        clearLines()
      }
    }
  | None => ()
  }
}

let handleHotspotClick = (targetSceneId: string) => {
  let action = () => {
    NavigationSupervisor.requestNavigation(targetSceneId)
    Promise.resolve()
  }

  switch InteractionGuard.attempt("scene_navigation", InteractionPolicies.sceneNavigation, action) {
  | Ok(_) => ()
  | Error(_) =>
    NotificationManager.dispatch({
      id: "",
      importance: Warning,
      context: Operation("hotspot_click"),
      message: "Switching too fast...",
      details: None,
      action: None,
      duration: NotificationTypes.defaultTimeoutMs(Warning),
      dismissible: true,
      createdAt: Date.now(),
    })
  }
}

// --- COMPATIBILITY ALIASES ---
module HotspotLineTypes = {
  type screenCoords = Types.screenCoords
  type customViewerProps = customViewerProps
}
