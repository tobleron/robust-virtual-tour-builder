let localAssetCount = (state: Types.state): int => {
  let sceneAssets =
    SceneInventory.getActiveScenes(state.inventory, state.sceneOrder)
    ->Belt.Array.keep(scene =>
      switch scene.file {
      | File(_) | Blob(_) => true
      | Url(_) => false
      }
    )
    ->Belt.Array.length
  let logoAssets = switch state.logo {
  | Some(File(_)) | Some(Blob(_)) => 1
  | _ => 0
  }
  sceneAssets + logoAssets
}

let saveToServerInner = async (~state, ~dispatch, ~onPhase: option<string => unit>=?) => {
  let projectData = ProjectSystem.encodeProjectFromState(state)
  let baseUpdatedAt = ServerVersion.forSession(~sessionId=state.sessionId)
  let snapshotResult = switch state.sessionId {
  | Some(id) =>
    await Api.ProjectApi.syncSnapshot(
      ~sessionId=id,
      ~projectData,
      ~origin=Manual,
      ~baseUpdatedAt?,
    )
  | None => await Api.ProjectApi.syncSnapshot(~projectData, ~origin=Manual)
  }

  switch snapshotResult {
  | Ok(syncResult) =>
    if state.sessionId == None {
      dispatch(Actions.SetSessionId(syncResult.sessionId))
    }
    /* The indicator belongs to the save that just happened, not only to the
       autosave. Without this a manual save that succeeded left the badge on
       "Not saved" from an earlier failure, which reads as if the work is still
       at risk when it is on the server. */
    SaveStatus.set(SaveStatus.Saved)
    /* A save the person asked for settles the intent flag as well, so the
       autosave does not immediately write the same thing again. */
    SaveIntent.clear(~caller="sidebar.manualSave")
    DraftRecord.clear(~projectId=syncResult.sessionId)
    LastServerSync.recordServerSignature(
      ~sessionId=syncResult.sessionId,
      ~signature=ProjectContentSignature.compute(state),
    )
    SaveStatus.setRestoredWork(false)
    LastServerSync.record(~sessionId=syncResult.sessionId)
    ServerVersion.record(~sessionId=syncResult.sessionId, ~updatedAt=syncResult.updatedAt)
    let assetsToSync = localAssetCount(state)
    if assetsToSync > 0 {
      switch onPhase {
      | Some(notify) => notify("Uploading " ++ Belt.Int.toString(assetsToSync) ++ " assets...")
      | None => ()
      }
      let assetResult = await Api.ProjectApi.syncSnapshotAssets(
        ~sessionId=syncResult.sessionId,
        ~state,
      )
      switch assetResult {
      | Ok(_) => true
      | Error(msg) =>
        NotificationManager.dispatch({
          id: "",
          importance: Error,
          context: Operation("sidebar_save_server"),
          message: "Server save failed while uploading assets",
          details: Some(msg),
          action: None,
          duration: NotificationTypes.defaultTimeoutMs(Error),
          dismissible: true,
          createdAt: Date.now(),
        })
        false
      }
    } else {
      true
    }
  | Error(msg) =>
    let conflict = String.includes(msg, "Status 409")
    SaveStatus.set(conflict ? SaveStatus.Conflict : SaveStatus.Failed(msg))
    /* A refused write is not a failed save on the server, and it already has its
       own message: the badge says the change is not saved and the two buttons
       ask which version wins. A toast on top of that was the first of three
       stacked messages for one 409. */
    if !conflict {
      NotificationManager.dispatch({
        id: "",
        importance: Error,
        context: Operation("sidebar_save_server"),
        message: "Server save failed",
        /* A sentence, not the machine string: the body, the status code and the
           timestamp stay in the log. */
        details: Some(ApiErrorMessage.toUserMessage(msg)),
        action: None,
        duration: NotificationTypes.defaultTimeoutMs(Error),
        dismissible: true,
        createdAt: Date.now(),
      })
    }
    false
  }
}

/* The server save is a save like any other: it writes the project document to
   the backend. It was the only save path that did not write a recovery-journal
   entry, so an interrupted server save left nothing to recover, while the same
   interruption on the offline path was recoverable. */
let saveToServer = async (~state: Types.state, ~dispatch, ~onPhase: option<string => unit>=?) => {
  let journalId = await OperationJournal.startOperation(
    ~operation="SaveProject",
    ~context=Logger.castToJson({
      "sceneCount": Array.length(
        SceneInventory.getActiveScenes(state.inventory, state.sceneOrder),
      ),
      "tourName": state.tourName,
      "target": "server",
      "stage": "started",
    }),
    ~retryable=true,
  )

  let success = await saveToServerInner(~state, ~dispatch, ~onPhase?)

  if success {
    let _ = await OperationJournal.completeOperation(journalId)
  } else {
    let _ = await OperationJournal.failOperation(journalId, "Server save failed")
  }
  success
}

let handleSave = async (~mode, ~getState, ~signal, ~onCancel, ~dispatch) => {
  let opIdRef = ref(None)

  try {
    let state: Types.state = getState()
    let opId = OperationLifecycle.start(
      ~type_=ProjectSave,
      ~scope=Blocking,
      ~phase="Initializing",
      ~meta=Logger.castToJson({
        "sceneCount": Array.length(
          SceneInventory.getActiveScenes(state.inventory, state.sceneOrder),
        ),
      }),
      (),
    )
    opIdRef := Some(opId)
    OperationLifecycle.registerCancel(opId, onCancel)

    let success = switch mode {
    | PersistencePreferences.Offline =>
      await ProjectManager.saveProject(
        state,
        ~signal,
        ~onProgress=(pct, _t, msg) => {
          SidebarLogic.updateProgress(~dispatch, ~onCancel, pct->Int.toFloat, msg, true, "Save")
        },
        ~opId,
      )
    | PersistencePreferences.Server =>
      SidebarLogic.updateProgress(~dispatch, ~onCancel, 10.0, "Saving metadata...", true, "Save")
      OperationLifecycle.progress(opId, 15.0, ~message="Saving metadata...", ~phase="Save", ())
      let assets = localAssetCount(state)
      let success = await saveToServer(~state, ~dispatch, ~onPhase=message => {
        SidebarLogic.updateProgress(~dispatch, ~onCancel, 70.0, message, true, "Save")
        OperationLifecycle.progress(opId, 70.0, ~message, ~phase="Uploading", ())
      })
      if success {
        let finalMessage = if assets > 0 {
          "Server snapshot saved with assets"
        } else {
          "Server snapshot saved"
        }
        OperationLifecycle.complete(opId, ~result=finalMessage, ())
      } else {
        OperationLifecycle.fail(opId, "Server save failed")
      }
      success
    | PersistencePreferences.Both =>
      SidebarLogic.updateProgress(~dispatch, ~onCancel, 10.0, "Saving metadata...", true, "Save")
      OperationLifecycle.progress(opId, 15.0, ~message="Saving metadata...", ~phase="Save", ())
      let serverSuccess = await saveToServer(~state, ~dispatch, ~onPhase=message => {
        SidebarLogic.updateProgress(~dispatch, ~onCancel, 45.0, message, true, "Save")
        OperationLifecycle.progress(opId, 45.0, ~message, ~phase="Uploading", ())
      })
      if serverSuccess {
        SidebarLogic.updateProgress(
          ~dispatch,
          ~onCancel,
          55.0,
          "Creating offline package...",
          true,
          "Save",
        )
        await ProjectManager.saveProject(
          state,
          ~signal,
          ~onProgress=(pct, _t, msg) => {
            let adjusted = 55.0 +. pct->Int.toFloat *. 0.45
            SidebarLogic.updateProgress(~dispatch, ~onCancel, adjusted, msg, true, "Save")
          },
          ~opId,
        )
      } else {
        false
      }
    }

    if success {
      let successLabel = switch mode {
      | PersistencePreferences.Offline => "Offline save complete"
      | PersistencePreferences.Server => "Server save complete"
      | PersistencePreferences.Both => "Server and offline save complete"
      }
      SidebarLogic.updateProgress(~dispatch, 100.0, successLabel, false, "")
      NotificationManager.dispatch({
        id: "",
        importance: Success,
        context: Operation("sidebar_save"),
        message: successLabel,
        details: None,
        action: None,
        duration: NotificationTypes.defaultTimeoutMs(Success),
        dismissible: true,
        createdAt: Date.now(),
      })
    } else if BrowserBindings.AbortSignal.aborted(signal) {
      SidebarLogic.updateProgress(~dispatch, 0.0, "Cancelled", false, "")
      NotificationManager.dispatch({
        id: "save-cancelled-notification",
        importance: Info,
        context: Operation("sidebar_save"),
        message: "Save Cancelled",
        details: None,
        action: None,
        duration: 5000,
        dismissible: true,
        createdAt: Date.now(),
      })
    } else {
      SidebarLogic.updateProgress(~dispatch, 0.0, "Save Failed", false, "")
    }
  } catch {
  | exn => {
      let (msg, _) = Logger.getErrorDetails(exn)
      SidebarLogic.updateProgress(~dispatch, 0.0, "Error", false, "")
      opIdRef.contents->Option.forEach(id => OperationLifecycle.fail(id, msg))
      NotificationManager.dispatch({
        id: "",
        importance: Error,
        context: Operation("sidebar_save"),
        message: "Save failed: " ++ msg,
        details: None,
        action: None,
        duration: NotificationTypes.defaultTimeoutMs(Error),
        dismissible: true,
        createdAt: Date.now(),
      })
    }
  }
}
