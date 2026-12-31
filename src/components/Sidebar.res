// @efficiency-role: ui-component

@scope(("window", "location")) @val external assignLocation: string => unit = "assign"
@val @scope("window")
external openSavedToursMaybe: option<unit => unit> = "__VTB_OPEN_TOUR_PICKER__"

let resetAndStartNewProject = () => {
  SessionStore.clearState()
  PersistenceLayer.clearSession()
  ignore(
    %raw(`(() => {
    window.__VTB_BOOT_PROJECT_DATA__ = undefined
    window.__VTB_BOOT_PROJECT_SESSION_ID__ = undefined
    window.__VTB_BOOT_PROJECT_LABEL__ = undefined
  })()`),
  )
  assignLocation("/builder")
}

@react.component
let make = React.memo(() => {
  let sceneSlice = AppContext.useSceneSlice()
  let uiSlice = AppContext.useUiSlice()
  let canUpload = Capability.useCapability(CanUpload)
  let dispatch = AppContext.useAppDispatch()
  let getState = AppContext.getBridgeState

  let fileInputRef = React.useRef(Nullable.null)
  let projectFileInputRef = React.useRef(Nullable.null)

  let (localTourName, setLocalTourName, commitTourName) = UseSidebarProcessing.useTourNameSync(sceneSlice, dispatch)
  /* A project that is still arriving has no name to edit yet: the field would
     take the typing and the load would replace it with the project's own name,
     with nothing marked dirty. The field says "Resolving..." while this is true. */
  let isProjectLoading = switch uiSlice.appMode {
  | SystemBlocking(ProjectLoading(_)) => true
  | _ => false
  }
  /* A boot load is a load too. src/index.js sets this flag while it fetches the
     project that was open, or restores a draft of it, and clears it when the
     project is in - that path never dispatches StartProjectLoad, so the app mode
     above does not see it. Without it the field stays enabled for the whole
     restore, takes a name the arriving project then overwrites (the silent loss
     load-window-keystrokes exists for), and the flip to disabled when the load
     finally registers drops focus mid-word. The window has to be the whole load,
     not the part of it the app mode knows about. */
  let bootLoadPending: unit => bool = %raw(`function () {
    try { return window.__VTB_BOOT_PROJECT_PENDING__ === true; } catch (e) { return false; }
  }`)
  let procState = UseSidebarProcessing.useProcessingState(fileInputRef)

  let totalHotspots =
    sceneSlice.scenes->Belt.Array.reduce(0, (acc, s) => acc + Array.length(s.hotspots))
  let teaserReady = totalHotspots >= 3
  /* A tour needs rooms to publish, not links between them. Requiring a hotspot
     refused a legitimate one-room tour and hid the validator's own sentences -
     "Scene 1 has no room name yet", "Missing link: ..." - behind a dead button.
     A single room is a real tour, and the validators below it say what is
     missing when something is. */
  let exportReady = Array.length(sceneSlice.scenes) > 0
  /* A scene with no room name stops the export. The publish dialog asks that
     question itself, at the moment it opens (SidebarActionsSupport.roomsUnnamedNow),
     so the answer cannot be a render behind the room the person just named. */
  /* The rooms a person has to name before Publish will work, by the name they
     are shown under, so the notice can point at one. */
  let unnamedRooms =
    sceneSlice.scenes->Belt.Array.keepMap(scene => {
      let label = scene.label->String.trim
      if label == "" || String.toLowerCase(label) == "untagged" {
        Some(scene.name)
      } else {
        None
      }
    })

  <div
    id="sidebar"
    className="relative w-[340px] min-w-[340px] bg-slate-50 flex flex-col z-[15000] shrink-0 h-full overflow-hidden font-ui"
  >
    <div className="relative w-full flex flex-col z-30 text-white shrink-0 sidebar-branding-header">
      <SidebarBranding />

      <SidebarActions
        exportReady
        unnamedRooms
        teaserReady
        isLinking={uiSlice.isLinking}
        onNew={() => {
          if Array.length(sceneSlice.scenes) > 0 {
            EventBus.dispatch(
              ShowModal({
                title: "Create New Project?",
                description: Some(
                  "Are you sure you want to discard the current project? All progress will be lost.",
                ),
                icon: Some("warning"),
                content: None,
                onClose: None,
                allowClose: Some(true),
                className: Some("modal-blue"),
                buttons: [
                  {
                    label: "Cancel",
                    class_: "bg-slate-100/10 text-white hover:bg-white/20",
                    onClick: () => (),
                    autoClose: Some(true), disabled: None,
                  },
                  {
                    label: "Discard & New",
                    class_: "bg-red-500/20 text-white hover:bg-red-500/40",
                    onClick: resetAndStartNewProject,
                    autoClose: Some(true), disabled: None,
                  },
                ],
              }),
            )
          } else {
            resetAndStartNewProject()
          }
        }}
        onSave={(~mode, ~signal, ~onCancel) => {
          // Unconditionally stop linking to ensure visual artifacts (yellow lines) are cleared
          Logger.info(~module_="Sidebar", ~message="FORCE_STOP_LINKING_ON_SAVE", ())
          dispatch(Actions.StopLinking)
          UseSidebarProcessing.handleSave(~mode, ~getState, ~signal, ~onCancel, ~dispatch)
        }}
        onLoad={(~signal as _, ~onCancel as _) => {
          let openLocalFile = () =>
            switch Nullable.toOption(projectFileInputRef.current) {
            | Some(el) => ReBindings.Dom.click(el)
            | None => ()
            }

          EventBus.dispatch(
            ShowModal({
              title: "Load Project",
              description: Some("Open a saved server tour or import a local .vt.zip package."),
              icon: Some("info"),
              content: None,
              onClose: None,
              allowClose: Some(true),
              className: Some("modal-blue"),
              buttons: [
                {
                  label: "Cancel",
                  class_: "bg-slate-100/10 text-white hover:bg-white/20",
                  onClick: () => (),
                  autoClose: Some(true), disabled: None,
                },
                {
                  label: "Open Saved Tour",
                  class_: "bg-blue-500/20 text-white hover:bg-blue-500/35",
                  onClick: () =>
                    switch openSavedToursMaybe {
                    | Some(openSavedTours) => openSavedTours()
                    | None => openLocalFile()
                    },
                  autoClose: Some(true), disabled: None,
                },
                {
                  label: "Import .vt.zip",
                  class_: "bg-white/10 text-white hover:bg-white/20",
                  onClick: () => openLocalFile(),
                  autoClose: Some(true), disabled: None,
                },
              ],
            }),
          )
          Promise.resolve()
        }}
        onSettings={() => {
          EventBus.dispatch(
            ShowModal({
              title: "Settings",
              description: None,
              icon: Some("info"),
              content: Some(<SidebarSettings />),
              onClose: None,
              allowClose: Some(true),
              className: Some("modal-blue modal-settings-panel"),
              buttons: [],
            }),
          )
        }}
        onExport={(~options, ~signal, ~onCancel) => {
          let state = getState()
          SidebarLogic.handleExport(
            sceneSlice.scenes,
            ~publishOptions=options,
            ~tourName=state.tourName,
            ~projectData=ProjectSystem.encodeProjectForExport(state),
            ~dispatch,
            ~signal,
            ~onCancel,
          )
        }}
        onTeaser={(~format, ~styleId, ~panSpeedId, ~signal, ~onCancel) => {
          // Seed the progress bar cancel callback so clicking "Cancel" aborts the signal.
          SidebarLogic.updateProgress(
            ~dispatch,
            ~onCancel,
            0.0,
            "Preparing teaser...",
            true,
            "Teaser",
          )
          FeatureLoaders.startTeaserLazy(
            format,
            Some(styleId),
            Some(panSpeedId),
            getState,
            dispatch,
            Some(signal),
            Some(onCancel),
          )
        }}
      />

      <input
        type_="file"
        ref={ReactDOM.Ref.domRef(fileInputRef)}
        multiple=true
        accept="image/jpeg,image/png,image/webp"
        className="hidden"
        id="sidebar-image-upload"
        onChange={e => {
          let target = JsxEvent.Form.target(e)->ReBindings.Dom.unsafeToElement
          SidebarLogic.handleUpload(ReBindings.Dom.getFiles(target), ~getState, ~dispatch)->ignore
        }}
      />
      <input
        type_="file"
        ref={ReactDOM.Ref.domRef(projectFileInputRef)}
        accept=".vt.zip,.zip"
        className="hidden"
        id="sidebar-project-upload"
        onChange={e => {
          let target = JsxEvent.Form.target(e)->ReBindings.Dom.unsafeToElement
          SidebarLogic.handleLoadProject(
            ReBindings.Dom.getFiles(target),
            ~getState,
            ~dispatch, // This now uses queue-aware dispatch!
            Array.length(sceneSlice.scenes),
            target,
          )->ignore
        }}
      />
    </div>

    <SidebarProjectInfo
      localTourName
      disabled={
        !canUpload ||
        sceneSlice.discoveringTitleCount > 0 ||
        isProjectLoading ||
        /* The boot flag stays set until the builder has rendered (it drives the
           overlay), so on its own it would keep this field closed after the
           project had already arrived. Rooms on screen are the end of the load. */
        bootLoadPending() && Belt.Array.length(sceneSlice.scenes) == 0
      }
      onTourNameChange={e => {
        let val = JsxEvent.Form.target(e)["value"]
        setLocalTourName(val)
      }}
      onTourNameCommit={e => {
        let val = JsxEvent.Focus.target(e)["value"]
        commitTourName(val)
      }}
      onUploadClick={() => {
        if canUpload {
          switch Nullable.toOption(fileInputRef.current) {
          | Some(el) => ReBindings.Dom.click(el)
          | None => ()
          }
        } else {
          Logger.debug(~module_="Sidebar", ~message="UPLOAD_TRIGGER_REJECTED_LOCK_HELD", ())
        }
      }}
    />

    <SidebarProcessing procState />

    <div
      className="sidebar-content flex-1 overflow-y-auto overflow-x-hidden custom-scrollbar flex flex-col bg-slate-50/50"
    >
      <div className="p-1 flex-1">
        <SceneList />
      </div>
    </div>
  </div>
})
