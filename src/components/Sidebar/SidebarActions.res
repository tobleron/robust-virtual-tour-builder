// @efficiency-role: ui-component

@react.component
let make = React.memo((
  ~onNew: unit => unit,
  ~onSave: (
    ~mode: PersistencePreferences.saveTarget,
    ~signal: BrowserBindings.AbortSignal.t,
    ~onCancel: unit => unit,
  ) => Promise.t<unit>,
  ~onLoad: (~signal: BrowserBindings.AbortSignal.t, ~onCancel: unit => unit) => Promise.t<unit>,
  ~onSettings: unit => unit,
  ~onExport: (
    ~options: SidebarBase.SidebarTypes.publishOptions,
    ~signal: BrowserBindings.AbortSignal.t,
    ~onCancel: unit => unit,
  ) => Promise.t<unit>,
  ~onTeaser: (
    ~format: string,
    ~styleId: string,
    ~panSpeedId: string,
    ~signal: BrowserBindings.AbortSignal.t,
    ~onCancel: unit => unit,
  ) => Promise.t<unit>,
  ~exportReady: bool,
  ~teaserReady: bool,
  ~isLinking: bool,
  ~unnamedRooms: array<string>,
) => {
  let isPermitted = Hooks.useIsInteractionPermitted()
  let (preferredSaveTarget, setPreferredSaveTarget) = React.useState(_ =>
    PersistencePreferences.get().preferredSaveTarget
  )
  let teaserStyleRequestRef: React.ref<SidebarActionsSupport.teaserRequest> = React.useRef(
    (SidebarActionsSupport.defaultTeaserRequest(): SidebarActionsSupport.teaserRequest),
  )
  let initialPublishOptions = SidebarActionsSupport.resetPublishOptions()
  let publishOptionsRef: React.ref<SidebarBase.SidebarTypes.publishOptions> = React.useRef(
    initialPublishOptions,
  )

  let saveAbortRef = React.useRef(None)
  let saveTargetRef = React.useRef(preferredSaveTarget)
  let (saveExecute, savePending, _saveThrottled) = UseInteraction.useInteraction(
    ~id="project_save",
    ~policy=InteractionPolicies.projectMutation,
    ~action=async () => {
      let ctrl = BrowserBindings.AbortController.make()
      saveAbortRef.current = Some(ctrl)
      let signal = BrowserBindings.AbortController.signal(ctrl)
      let onCancel = () => {
        switch saveAbortRef.current {
        | Some(c) => BrowserBindings.AbortController.abort(c)
        | None => ()
        }
      }
      await onSave(~mode=saveTargetRef.current, ~signal, ~onCancel)
      saveAbortRef.current = None
    },
  )

  React.useEffect1(() => {
    saveTargetRef.current = preferredSaveTarget
    None
  }, [preferredSaveTarget])

  let runSaveForTarget = target => {
    setPreferredSaveTarget(_ => target)
    saveTargetRef.current = target
    PersistencePreferences.setPreferredSaveTarget(target)->ignore
    let _ = saveExecute()
  }

  let loadAbortRef = React.useRef(None)
  let (loadExecute, loadPending, _loadThrottled) = UseInteraction.useInteraction(
    ~id="project_load",
    ~policy=InteractionPolicies.projectMutation,
    ~action=async () => {
      let ctrl = BrowserBindings.AbortController.make()
      loadAbortRef.current = Some(ctrl)
      let signal = BrowserBindings.AbortController.signal(ctrl)
      let onCancel = () => {
        switch loadAbortRef.current {
        | Some(c) => BrowserBindings.AbortController.abort(c)
        | None => ()
        }
      }
      await onLoad(~signal, ~onCancel)
      loadAbortRef.current = None
    },
  )

  let exportAbortRef = React.useRef(None)
  let (
    exportExecute,
    exportPending,
    _exportThrottled,
  ) = UseInteraction.useInteraction(
    ~id="project_export",
    ~policy=InteractionPolicies.projectMutation,
    ~action=async () => {
      let ctrl = BrowserBindings.AbortController.make()
      exportAbortRef.current = Some(ctrl)
      let signal = BrowserBindings.AbortController.signal(ctrl)
      let onCancel = () => {
        switch exportAbortRef.current {
        | Some(c) => BrowserBindings.AbortController.abort(c)
        | None => ()
        }
      }
      await onExport(~options=publishOptionsRef.current, ~signal, ~onCancel)
      exportAbortRef.current = None
    },
  )

  let teaserAbortRef = React.useRef(None)
  let (
    teaserExecute,
    teaserPending,
    _teaserThrottled,
  ) = UseInteraction.useInteraction(
    ~id="project_teaser",
    ~policy=InteractionPolicies.projectMutation,
    ~action=async () => {
      let ctrl = BrowserBindings.AbortController.make()
      teaserAbortRef.current = Some(ctrl)
      let signal = BrowserBindings.AbortController.signal(ctrl)
      let onCancel = () => {
        switch teaserAbortRef.current {
        | Some(c) => BrowserBindings.AbortController.abort(c)
        | None => ()
        }
      }
      await onTeaser(
        ~format=teaserStyleRequestRef.current.format,
        ~styleId=teaserStyleRequestRef.current.styleId,
        ~panSpeedId=teaserStyleRequestRef.current.panSpeedId,
        ~signal,
        ~onCancel,
      )
      teaserAbortRef.current = None
    },
  )

  React.useEffect0(() => {
    Logger.initialized(~module_="SidebarActions")
    None
  })

  <div className="px-5 pb-6">
    <div className="grid grid-cols-4 gap-2 mb-3">
      <button
        className="sidebar-action-btn-square hover-lift active-push group focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-white/50 disabled:opacity-50 disabled:cursor-not-allowed"
        onClick={_ => onNew()}
        disabled={!isPermitted}
        ariaLabel="New"
      >
        <LucideIcons.FilePlus size=20 strokeWidth=1.0 />
        <span> {React.string("New")} </span>
      </button>

      <button
        className="sidebar-action-btn-square hover-lift active-push group focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-white/50 disabled:opacity-50 disabled:cursor-not-allowed"
        onClick={_ => {
          EventBus.dispatch(
            ShowModal(
              SidebarActionsSupport.saveModalConfig(~preferredSaveTarget, ~runSaveForTarget),
            ),
          )
        }}
        disabled={!isPermitted || savePending}
        ariaLabel={SidebarActionsSupport.saveTargetLabel(preferredSaveTarget)}
        title={SidebarActionsSupport.saveTargetLabel(preferredSaveTarget)}
      >
        <LucideIcons.Save size=20 strokeWidth=1.0 />
        <span> {React.string("Save")} </span>
      </button>

      <button
        className="sidebar-action-btn-square hover-lift active-push group focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-white/50 disabled:opacity-50 disabled:cursor-not-allowed"
        onClick={_ => {
          let _ = loadExecute()
        }}
        disabled={!isPermitted || loadPending}
        ariaLabel="Load"
      >
        <LucideIcons.FolderOpen size=20 strokeWidth=1.0 />
        <span> {React.string("Load")} </span>
      </button>

      <button
        className="sidebar-action-btn-square hover-lift active-push group focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-white/50 disabled:opacity-50 disabled:cursor-not-allowed"
        onClick={_ => onSettings()}
        disabled={!isPermitted}
        ariaLabel="Settings"
      >
        <LucideIcons.Settings size=20 strokeWidth=1.0 />
        <span> {React.string("Settings")} </span>
      </button>
    </div>

    <div className="grid grid-cols-2 gap-2">
      <button
        className="sidebar-action-btn-wide hover-lift active-push group focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-white/50 disabled:opacity-50 disabled:cursor-not-allowed"
        disabled={!exportReady || !isPermitted || exportPending}
        onClick={_ => {
          let nextOptions = SidebarActionsSupport.resetPublishOptions()
          publishOptionsRef.current = nextOptions
          /* Read the gate now, not from the render that drew this button: the
             click that opens the dialog is also the blur that commits a room
             name just typed, so the render value can be one edit stale. */
          let roomsUnnamed =
            SidebarActionsSupport.roomsUnnamedNow(AppStateBridge.stateValueRef.contents)
          EventBus.dispatch(
            ShowModal(
              SidebarActionsSupport.publishModalConfig(
                ~roomsUnnamed,
                ~onOptionsChanged={opts => publishOptionsRef.current = opts},
                ~onPublish={
                  () => {
                    Logger.warn(
                      ~module_="SidebarActions",
                      ~message="PUBLISH_CONFIRMED_CLICK",
                      ~data=Some({
                        "roomsUnnamed": roomsUnnamed ? "true" : "false",
                        "exportReady": exportReady ? "true" : "false",
                        "exportPending": exportPending ? "true" : "false",
                      }),
                      (),
                    )
                    let _ = exportExecute()
                  }
                },
              ),
            ),
          )
        }}
        ariaLabel="Publish Tour"
      >
        <LucideIcons.Download
          className="text-white transition-all duration-300" size=20 strokeWidth=1.0
        />
        <span> {React.string("Publish")} </span>
      </button>

      <button
        className="sidebar-action-btn-wide hover-lift active-push group focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-white/50 disabled:opacity-50 disabled:cursor-not-allowed"
        disabled={!teaserReady || !isPermitted || isLinking || teaserPending}
        onClick={_ => {
          EventBus.dispatch(
            ShowModal(
              SidebarActionsSupport.teaserModalConfig(~teaserStyleRequestRef, ~onSelect=() => {
                let _ = teaserExecute()
              }),
            ),
          )
        }}
        ariaLabel="Create Teaser"
      >
        <LucideIcons.Film
          className="text-white transition-all duration-300" size=20 strokeWidth=1.0
        />
        <span> {React.string("Teaser")} </span>
      </button>
    </div>
    /* A disabled Publish that does not say why is the dead click moved one
       level down: the person knows they cannot publish, not what to do about
       it. This names the rooms holding the tour, and goes the moment the last
       one has a name. */
    /* The Teaser button is disabled until the tour has three links, and a
       disabled button that does not say why is the dead click one level down:
       the person knows they cannot make a teaser, not what to do about it.
       This says what is missing and goes as soon as the links are there. */
    {if !teaserReady && Array.length(unnamedRooms) == 0 {
      <p dataTestId="teaser-gate-notice" className="text-[11px] leading-tight text-amber-200/90 px-1">
        {React.string(
          "A teaser needs at least three links between rooms to walk. Add a link from the viewer, then try again.",
        )}
      </p>
    } else {
      React.null
    }}
    {if Array.length(unnamedRooms) > 0 {
      let first = Belt.Array.getUnsafe(unnamedRooms, 0)
      let message = if Array.length(unnamedRooms) == 1 {
        "Name 1 room to publish: " ++ first
      } else {
        "Name " ++
        Int.toString(Array.length(unnamedRooms)) ++
        " rooms to publish: " ++
        first ++
        " and " ++
        Int.toString(Array.length(unnamedRooms) - 1) ++
        " more"
      }
      <p dataTestId="publish-gate-notice" className="text-[11px] leading-tight text-amber-200/90 px-1">
        {React.string(message)}
      </p>
    } else {
      React.null
    }}
  </div>
})
