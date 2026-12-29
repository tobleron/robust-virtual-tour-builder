open SidebarBase
open ReBindings

@val external setTimeoutMs: (unit => unit, int) => int = "setTimeout"

@get external value: 'a => string = "value"
@set external set_value: ('a, string) => unit = "value"

/* The same project can reach finalize more than once for one load. Each call
   used to reset the viewer system, and a reset that lands after the scene load
   has built its viewer destroys it, leaving a blank tour. The reset is fenced
   on project identity so it happens once per project. */
let lastResetSession: ref<string> = ref("")

let finalizeLoadedProject = async (
  ~sessionId: string,
  ~projectData: JSON.t,
  ~getState: unit => Types.state,
  ~dispatch: Actions.action => unit,
  ~opId: OperationLifecycle.operationId,
  ~loadSettled: ref<bool>,
  ~finalizeStageStarted: ref<bool>,
) => {
  if !loadSettled.contents {
    /* A saved project can carry scenes nothing links to, and an imported one
       can carry a room whose photo never arrived; the report that names both
       used to reach nobody. One message, from one place, for every load. */
    ProjectSystem.notifyProjectReport(projectData)
    /* Re-keying the scene-load effect and tearing down the previous viewer are
       separate decisions: the first must always happen when the project
       changes, the second only when there is something stale to clear. */
    ViewerSystem.bumpGeneration()
    if lastResetSession.contents != sessionId {
      lastResetSession := sessionId
      ViewerSystem.resetState()
      /* The source-url cache is keyed by scene id, and two projects can share
         scene ids. Without clearing it the new project's scene-1 resolves to
         the previous project's image, which is a wrong image at best and a
         revoked blob URL at worst. */
      SceneCache.clearAll()
      /* The project being replaced may still own a navigation task: a load that
         starts while that task is in flight gets its own scene load aborted as
         stale, which left the tour with no viewer at all. A project load
         replaces the navigation context, so the old task goes with it. */
      NavigationSupervisor.reset()
    }
    if OperationLifecycle.isActive(opId) {
      OperationLifecycle.progress(
        opId,
        88.0,
        ~message="Applying project state...",
        ~phase="Project Load",
        (),
      )
    }
    dispatch(Actions.SetSessionId(sessionId))
    dispatch(Actions.LoadProject(projectData))
    /* An "Upload Summary" describes the upload that produced a project, not the
       act of opening one. Re-showing it on every load left the modal state open
       with nothing on screen to close: Save, Publish and Teaser all read
       "a modal is open" and stayed disabled for the rest of the session, which
       is what made a reloaded tour impossible to publish. The upload flow shows
       its own summary; loading only has to make sure a scene is active. */
    let _ = setTimeoutMs(
      () => {
        let loadedState = getState()
        let loadedScenes = SceneInventory.getActiveScenes(
          loadedState.inventory,
          loadedState.sceneOrder,
        )
        if loadedState.activeIndex == -1 && Array.length(loadedScenes) > 0 {
          dispatch(Actions.SetActiveScene(0, 0.0, 0.0, None))
        }
      },
      0,
    )

    finalizeStageStarted := true
    if !loadSettled.contents {
      loadSettled := true
      /* Unlock on the document, not on the renderer. Two sequential waits for
         the viewer used to hold the whole interface shut for up to two
         minutes, and when the viewer never settled the user sat behind a
         spinner and then got a warning anyway. */
      SidebarProjectLoadLifecycle.completeReady(~dispatch, ~opId)

      let _ = await SidebarProjectLoadReadiness.waitForProjectReady(
        ~getState,
        ~opId,
        ~maxWaitMs=15000,
      )->Promise.then(ready => {
        switch ready {
        | Ok(_) => Promise.resolve()
        | Error(waitMsg) =>
          switch SidebarProjectLoadReadiness.viewerFailure(~getState) {
          | Some(failure) => SidebarProjectLoadLifecycle.warnViewerFailed(~message=failure)
          | None => SidebarProjectLoadLifecycle.warnViewerSlow(~waitMsg)
          }
          Promise.resolve()
        }
      })
    }
  }
}

let handleSavedProjectLoad = async (
  ~sessionId: string,
  ~projectData: JSON.t,
  ~label: string,
  ~getState: unit => Types.state,
  ~dispatch: Actions.action => unit,
) => {
  SessionStore.clearState()
  /* Stamp the project identity before anything is dispatched, so no viewer is
     ever built for a project the state has not recorded yet. */
  dispatch(Actions.SetSessionId(sessionId))
  let loadSettled = ref(false)
  let finalizeStageStarted = ref(false)

  dispatch(Actions.DispatchAppFsmEvent(StartProjectLoad({name: label})))

  let opId = OperationLifecycle.start(
    ~type_=ProjectLoad,
    ~scope=Blocking,
    ~phase="Project Load",
    ~meta=Logger.castToJson({"label": label, "source": "saved_project"}),
    ~visibleAfterMs=0,
    (),
  )
  let onCancel = () =>
    SidebarProjectLoadLifecycle.handleCancel(
      ~dispatch,
      ~opId,
      ~loadSettled,
      ~finalizeStageStarted,
      ~abortRequest=() => (),
    )

  OperationLifecycle.registerCancel(opId, onCancel)
  updateProgress(~dispatch, ~onCancel, 0.0, "Loading project...", true, "Project Load")

  Logger.startOperation(
    ~module_="Sidebar",
    ~operation="PROJECT_LOAD",
    ~data={"label": label, "source": "saved_project"},
    (),
  )

  try {
    if OperationLifecycle.isActive(opId) {
      OperationLifecycle.progress(
        opId,
        42.0,
        ~message="Preparing saved project...",
        ~phase="Project Load",
        (),
      )
    }
    await finalizeLoadedProject(
      ~sessionId,
      ~projectData,
      ~getState,
      ~dispatch,
      ~opId,
      ~loadSettled,
      ~finalizeStageStarted,
    )
  } catch {
  | JsExn(exn) =>
    let msg = exn->JsExn.message->Option.getOr("Unexpected project load error")
    SidebarProjectLoadLifecycle.finalizeFailure(~dispatch, ~opId, ~loadSettled, ~msg)
    JsError.throwWithMessage(msg)
  | _ =>
    let msg = "Unexpected project load error"
    SidebarProjectLoadLifecycle.finalizeFailure(~dispatch, ~opId, ~loadSettled, ~msg)
    JsError.throwWithMessage(msg)
  }
}

let handleLoadProject = async (
  filesOpt,
  ~getState: unit => Types.state,
  ~dispatch: Actions.action => unit,
  ~sceneCount: int,
  target,
) => {
  switch filesOpt {
  | Some(files) if FileList.length(files) > 0 =>
    Logger.info(
      ~module_="SidebarLogic",
      ~message="PROJECT_LOAD_HANDLER_INVOKED",
      ~data=Some(
        Logger.castToJson({
          "fileCount": FileList.length(files),
          "sceneCount": sceneCount,
        }),
      ),
      (),
    )
    SessionStore.clearState()
    try {
      switch FileList.item(files, 0) {
      | Some(file) =>
        let controller = BrowserBindings.AbortController.make()
        let signal = BrowserBindings.AbortController.signal(controller)
        let loadSettled = ref(false)
        let finalizeStageStarted = ref(false)
        dispatch(Actions.DispatchAppFsmEvent(StartProjectLoad({name: File.name(file)})))

        let opId = OperationLifecycle.start(
          ~type_=ProjectLoad,
          ~scope=Blocking,
          ~phase="Project Load",
          ~meta=Logger.castToJson({
            "filename": File.name(file),
            "size": File.size(file),
          }),
          (),
        )
        let abort = () => SidebarProjectLoadLifecycle.abortRequest(~signal, controller)
        let fail = msg =>
          SidebarProjectLoadLifecycle.finalizeFailure(~dispatch, ~opId, ~loadSettled, ~msg)
        let onCancel = () =>
          SidebarProjectLoadLifecycle.handleCancel(
            ~dispatch,
            ~opId,
            ~loadSettled,
            ~finalizeStageStarted,
            ~abortRequest=abort,
          )

        OperationLifecycle.registerCancel(opId, onCancel)
        updateProgress(~dispatch, ~onCancel, 0.0, "Loading project...", true, "Project Load")

        Logger.startOperation(
          ~module_="Sidebar",
          ~operation="PROJECT_LOAD",
          ~data={"filename": File.name(file), "size": File.size(file)},
          (),
        )

        let timeoutId = ReBindings.Window.setTimeout(() => {
          abort()
          fail("Project load timed out. Please retry.")
        }, 120000)

        try {
          let projectDataResult = await ProjectManager.loadProject(
            file,
            ~signal,
            ~onProgress=(pct, _t, msg) => {
              if !loadSettled.contents {
                updateProgress(~dispatch, pct->Int.toFloat, msg, true, "Project Load")
              }
            },
            ~opId,
          )

          ReBindings.Window.clearTimeout(timeoutId)

          if !loadSettled.contents {
            switch projectDataResult {
            | Ok((sessionId, projectData)) =>
              await finalizeLoadedProject(
                ~sessionId,
                ~projectData,
                ~getState,
                ~dispatch,
                ~opId,
                ~loadSettled,
                ~finalizeStageStarted,
              )
            | Error(msg) =>
              Logger.info(
                ~module_="SidebarLogic",
                ~message="PROJECT_LOAD_FAILED_DISPATCHING_NOTIF",
                ~data=Some({"error": msg}),
                (),
              )
              fail(msg)
            }
          }
        } catch {
        | JsExn(exn) =>
          ReBindings.Window.clearTimeout(timeoutId)
          fail(exn->JsExn.message->Option.getOr("Unexpected project load error"))
        | _ =>
          ReBindings.Window.clearTimeout(timeoutId)
          fail("Unexpected project load error")
        }
      | None => ()
      }
    } catch {
    | _ => updateProgress(~dispatch, 0.0, "Error", false, "")
    }
    set_value(target, "")
  | _ => ()
  }
}
