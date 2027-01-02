open Types
open ReBindings

module InnerApp = {
  module HeadlessWindow = {
    type t
    @val external window: t = "window"
    @set external setLoadProject: (t, JSON.t => unit) => unit = "__VTB_LOAD_PROJECT__"
    @set external setSessionId: (t, string => unit) => unit = "__VTB_SET_SESSION_ID__"
    @set
    external setLoadSavedProject: (t, (string, JSON.t, string) => Promise.t<unit>) => unit =
      "__VTB_LOAD_SAVED_PROJECT__"
  }

  @val external bootProjectData: option<JSON.t> = "window.__VTB_BOOT_PROJECT_DATA__"
  @val external bootProjectSessionId: option<string> = "window.__VTB_BOOT_PROJECT_SESSION_ID__"
  @val external bootProjectLabel: option<string> = "window.__VTB_BOOT_PROJECT_LABEL__"
  @val external bootProjectUpdatedAt: option<string> = "window.__VTB_BOOT_PROJECT_UPDATED_AT__"
  @val external setTimeoutMs: (unit => unit, int) => int = "setTimeout"
  @val external clearTimeoutMs: int => unit = "clearTimeout"
  @val @scope("document") external documentVisibilityState: string = "visibilityState"

  let localAssetSyncSignature = (state: state): string => {
    let sceneMarkers = SceneInventory.getActiveScenes(
      state.inventory,
      state.sceneOrder,
    )->Belt.Array.keepMap(scene =>
      switch scene.file {
      | File(_) | Blob(_) => Some(scene.id ++ ":" ++ scene.name)
      | Url(_) => None
      }
    )
    let logoMarker = switch state.logo {
    | Some(File(_)) | Some(Blob(_)) => "logo_upload"
    | _ => ""
    }
    let allMarkers = if logoMarker == "" {
      sceneMarkers
    } else {
      Belt.Array.concat(sceneMarkers, [logoMarker])
    }
    allMarkers->Array.join("|")
  }

  type cadencePolicy = {
    idleDelayMs: int,
    burstDelayMs: int,
    maxStalenessMs: int,
    burstThreshold: int,
  }

  let cadencePolicy = cadence =>
    switch cadence {
    | PersistencePreferences.Conservative => {
        idleDelayMs: 6500,
        burstDelayMs: 2600,
        maxStalenessMs: 90000,
        burstThreshold: 7,
      }
    | PersistencePreferences.Balanced => {
        idleDelayMs: 4000,
        burstDelayMs: 1800,
        maxStalenessMs: 45000,
        burstThreshold: 5,
      }
    | PersistencePreferences.Frequent => {
        idleDelayMs: 2500,
        burstDelayMs: 1200,
        maxStalenessMs: 20000,
        burstThreshold: 4,
      }
    }

  let canSyncToServer = () =>
    switch Dom.Storage2.localStorage->Dom.Storage2.getItem("auth_token") {
    | Some(token) => token != ""
    | None => Constants.isDebugBuild()
    }

  let intMax = (a: int, b: int) =>
    if a > b {
      a
    } else {
      b
    }
  let intMin = (a: int, b: int) =>
    if a < b {
      a
    } else {
      b
    }

  @react.component
  let make = () => {
    PerfUtils.useRenderBudget("InnerApp")
    let state = AppContext.useAppState()
    let dispatch = AppContext.useAppDispatch()
    let isSystemLocked = Capability.useIsSystemLocked()
    let isExporting = switch state.appMode {
    | SystemBlocking(Exporting(_)) => true
    | _ => false
    }
    let isProjectLoading = switch state.appMode {
    | SystemBlocking(ProjectLoading(_)) => true
    | _ => false
    }
    /* The badge and the save gate have to come from the same state. While a
       project is being opened the form is not populated yet, and a name typed
       into it in that window is replaced when the load lands - so "All changes
       saved" over that screen was a claim about a tour that was not there yet.
       While the gate is shut for a load, the badge says the tour is opening;
       when the load finishes it goes back to what the intent flag says. */
    React.useEffect1(() => {
      if isProjectLoading {
        SaveStatus.set(SaveStatus.Loading)
      } else {
        switch SaveStatus.get() {
        | SaveStatus.Loading =>
          SaveStatus.set(SaveIntent.isDirty() ? SaveStatus.Saving : SaveStatus.Saved)
        | _ => ()
        }
      }
      None
    }, [isProjectLoading])
    let snapshotTimeoutRef = React.useRef(None)
    let baselineSessionRef = React.useRef(None)
    let lastSentPayloadRef = React.useRef(None)
    let lastSnapshotRevisionRef = React.useRef(-1)
    let lastAssetSyncSignatureRef = React.useRef("")
    let latestStateRef = React.useRef(state)
    let dirtySinceMsRef = React.useRef(0.0)
    let lastChangeAtMsRef = React.useRef(0.0)
    let lastServerSyncAtMsRef = React.useRef(0.0)
    let burstChangeCountRef = React.useRef(0)
    let syncInFlightRef = React.useRef(false)
    let syncRefs: AppAutosave.syncRefs = {
      snapshotTimeoutRef,
      baselineSessionRef,
      lastSentPayloadRef,
      lastSnapshotRevisionRef,
      lastAssetSyncSignatureRef,
      latestStateRef,
      dirtySinceMsRef,
      lastChangeAtMsRef,
      lastServerSyncAtMsRef,
      burstChangeCountRef,
      syncInFlightRef,
    }

    latestStateRef.current = state
    let getState = () => latestStateRef.current
    /* A builder that was asked for a saved tour and did not get one keeps the
       notice on screen and stays out of the save path until it does. */
    let (bootBlockedReason, setBootBlockedReason) = React.useState(() =>
      LastProject.savingBlockedReason()
    )
    let bootBlocked = Belt.Option.isSome(bootBlockedReason)
    /* A control that refuses input has to have a way out, and the badge has to
       tell the truth while it is shut. If the tour the person expected did not
       open, saving is off until they start a new tour or it arrives - and the
       badge says so instead of claiming the work is saved. */
    React.useEffect1(() => {
      if bootBlocked {
        SaveStatus.set(SaveStatus.Blocked)
      } else {
        switch SaveStatus.get() {
        | SaveStatus.Blocked => SaveStatus.set(SaveIntent.isDirty() ? SaveStatus.Saving : SaveStatus.Saved)
        | _ => ()
        }
      }
      None
    }, [bootBlocked])
    let startNewTour = () => {
      LastProject.clear()
      LastProject.unblockSaving()
      setBootBlockedReason(_ => None)
    }
    /* The open project is what a reload comes back to: its id goes in the
       address bar and in local storage, so the next load has something to
       ask for instead of an empty builder. */
    React.useEffect2(() => {
      switch state.sessionId {
      | Some(id) =>
        LastProject.remember(~sessionId=id, ~label=state.tourName)
        LastProject.syncUrl(~sessionId=id)
      | None => ()
      }
      None
    }, (state.sessionId, state.tourName))
    let loadSavedProject = (~sessionId, ~projectData, ~label) =>
      SidebarProjectLoadFlow.handleSavedProjectLoad(
        ~sessionId,
        ~projectData,
        ~label,
        ~getState,
        ~dispatch,
      )

    AppEffects.useSystemLockLogging(~isSystemLocked)
    AppEffects.useBodyModeClasses(~isExporting, ~isProjectLoading)
    AppEffects.useInitComplete(~dispatch)
    /* Captured on the first render, before the boot sync can record a newer
       one: the draft has to be compared against the sync that happened before
       this page loaded, not against one this page just made. */
    let bootLastSyncAt = React.useRef(
      switch bootProjectSessionId {
      | Some(id) => LastServerSync.read(~sessionId=id)
      | None => None
      },
    )
    /* Same reason as the sync time above: the first autosave of this page
       rewrites the draft signature with what is on screen, so the leftover
       draft's own signature has to be read before any of that runs. */
    let bootDraftSignature = React.useRef(LastServerSync.readDraftSignature())
    /* And the record for this project, for the same reason: opening the project
       writes a draft - and therefore a record - so a record read after the load
       would describe the copy the server just handed over instead of the work
       left behind on this device. */
    let bootDraftRecord = React.useRef(
      switch bootProjectSessionId {
      | Some(id) => DraftRecord.read(~projectId=id)
      | None => None
      },
    )
    AppEffects.useBootProject(
      ~bootProjectData,
      ~bootProjectSessionId,
      ~bootProjectLabel,
      ~bootProjectUpdatedAt,
      ~bootLastSyncAt=bootLastSyncAt.current,
      /* What the draft is compared against is the copy the server last accepted
         for this project, not whatever the store happens to hold at the moment
         this runs. Boot reads storage and decides asynchronously, so the project
         was sometimes still empty when the comparison happened: the record was
         then compared against "Untitled Tour|" and every clean reopen said the
         last session's changes had not been restored - a false statement about
         the person's work. The accepted signature is persisted, so it answers the
         same question before and after the load. */
      ~getContentSignature=() =>
        switch bootProjectSessionId {
        | Some(id) =>
          switch LastServerSync.readServerSignature(~sessionId=id) {
          | Some(accepted) => accepted
          | None => ProjectContentSignature.compute(getState())
          }
        | None => ProjectContentSignature.compute(getState())
        },
      ~bootDraftSignature=bootDraftSignature.current,
      ~bootDraftRecord=bootDraftRecord.current,
      ~loadSavedProject,
      ~dispatch,
    )
    AppAutosave.useScheduledServerAutosave(
      ~state,
      ~isProjectLoading,
      ~bootBlocked,
      ~dispatch,
      ~refs=syncRefs,
      ~cadencePolicy=cadence => (cadencePolicy(cadence) :> AppAutosave.cadencePolicy),
      ~canSyncToServer,
      ~localAssetSyncSignature,
    )
    AppAutosave.useFlushServerAutosave(
      ~isProjectLoading,
      ~bootBlocked,
      ~dispatch,
      ~refs=syncRefs,
      ~canSyncToServer,
      ~localAssetSyncSignature,
    )
    AppEffects.useExposeState(~state)
    AppEffects.useExposeScenes(~state)
    AppEffects.useExposeLifecycleBridges()
    AppEffects.useExposeCircuitBreakers()

    React.useEffect1(() => {
      let loadProjectFn = data => {
        /* The boot fetch was issued before this app existed, so the moment the
           project is applied is the earliest this tab can say the load was
           asked for. */
        SaveIntent.markLoadRequest(~caller="boot")
        dispatch(Actions.LoadProject(data))
      }
      HeadlessWindow.setLoadProject(HeadlessWindow.window, loadProjectFn)
      None
    }, [dispatch])

    React.useEffect1(() => {
      let setSessionIdFn = id => dispatch(Actions.SetSessionId(id))
      HeadlessWindow.setSessionId(HeadlessWindow.window, setSessionIdFn)
      None
    }, [dispatch])

    React.useEffect1(() => {
      let loadSavedProjectFn = (sessionId, projectData, label) =>
        loadSavedProject(~sessionId, ~projectData, ~label)
      HeadlessWindow.setLoadSavedProject(HeadlessWindow.window, loadSavedProjectFn)
      None
    }, [dispatch])

    <div id="app-shell" className="flex h-screen w-screen overflow-hidden bg-slate-900">
      {switch bootBlockedReason {
      | Some(reason) => <BootRestoreNotice reason onStartNewTour={startNewTour} />
      | None => React.null
      }}
      <OfflineBanner />
      {if isSystemLocked {
        <div className="interaction-lock-overlay">
          <div className="spinner" />
        </div>
      } else {
        React.null
      }}

      <AppErrorBoundary
        featureName="Sidebar" fallback={<FeatureCrashFallback featureName="Sidebar" />}
      >
        <Sidebar />
      </AppErrorBoundary>

      <AppErrorBoundary
        featureName="ViewerSurface" fallback={<FeatureCrashFallback featureName="Viewer Surface" />}
      >
        <main
          id="viewer-container"
          role="main"
          className={`viewer-main-container relative w-full h-full overflow-hidden select-none touch-none ${state.isLinking
              ? "linking-mode"
              : ""} ${state.movingHotspot != None ? "moving-hotspot" : ""}`}
        >
          <div id="viewer-stage" className="relative w-full h-full">
            /* Panorama Layers */
            <div
              id="panorama-a"
              className="panorama-layer active"
              role="img"
              ariaLabel="Primary Panorama Viewer"
            />
            <div
              id="panorama-b"
              className="panorama-layer"
              role="img"
              ariaLabel="Secondary Panorama Viewer"
            />

            <div id="cursor-guide" ariaHidden=true />

            <ViewerMissingImage scene={Belt.Array.get(
              SceneInventory.getActiveScenes(state.inventory, state.sceneOrder),
              state.activeIndex,
            )} />

            <div id="viewer-scene-elements-layer">
              <ViewerSceneElements />
            </div>

            /* Viewer UI Layer */
            <div id="viewer-ui-layer">
              <ViewerUI />
              <VisualPipeline />
            </div>

            <NotificationCenter />
          </div>

          {if Array.length(SceneInventory.getActiveScenes(state.inventory, state.sceneOrder)) == 0 {
            <div id="placeholder-text" className="viewer-placeholder" ariaLive=#polite>
              <h2> {React.string("Ready to build.")} </h2>
            </div>
          } else {
            React.null
          }}

          <div id="modal-container">
            <ModalContext />
            <RecoveryCheck />
            <CriticalErrorMonitor />
          </div>
        </main>
      </AppErrorBoundary>

      <Navigation.Controller />
      <AppErrorBoundary featureName="ViewerManager" fallback={React.null}>
        <ViewerManager />
      </AppErrorBoundary>
      <AppErrorBoundary featureName="Simulation" fallback={React.null}>
        <Simulation />
      </AppErrorBoundary>
      <AppErrorBoundary featureName="ThumbnailProjectSystem" fallback={React.null}>
        <ThumbnailProjectSystem />
      </AppErrorBoundary>
    </div>
  }
}

@react.component
let make = (~initialState=?, ()) => {
  <AppContext.Provider ?initialState>
    <AppErrorBoundary>
      <Shadcn.Tooltip.Provider delayDuration=Constants.tooltipDelayDuration>
        <InnerApp />
      </Shadcn.Tooltip.Provider>
    </AppErrorBoundary>
  </AppContext.Provider>
}
