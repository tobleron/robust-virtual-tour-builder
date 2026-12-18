open SidebarBase
open ReBindings

@get external value: 'a => string = "value"
@set external set_value: ('a, string) => unit = "value"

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
    ViewerSystem.resetState()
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
    /* The upload summary belongs to the upload that produced the images, not to
       every later open of the project. Opening a saved tour used to throw the
       summary dialog over the toolbar again, which read as a warning about work
       the user had not just done and had to be dismissed before anything could
       be clicked. It is still shown once, by the upload flow, in
       SidebarUploadLogic. */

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
          SidebarProjectLoadLifecycle.warnViewerSlow(~waitMsg)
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
