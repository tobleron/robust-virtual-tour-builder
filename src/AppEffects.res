// @efficiency-role: state-hook
open Types
open Actions
open ReBindings

module BootWindow = {
  type t
  @val external window: t = "window"
  @get
  external getSetBuilderBootState: t => option<(bool, string) => unit> =
    "__VTB_SET_BUILDER_BOOT_STATE__"
}

let clearBuilderBootState = () => {
  BootWindow.getSetBuilderBootState(BootWindow.window)->Option.forEach(fn => fn(false, ""))
}

let useSystemLockLogging = (~isSystemLocked: bool) => {
  React.useEffect1(() => {
    Logger.debug(
      ~module_="App",
      ~message="SYSTEM_LOCKED_STATUS: " ++ (isSystemLocked ? "LOCKED" : "UNLOCKED"),
      (),
    )
    None
  }, [isSystemLocked])
}

let useBodyModeClasses = (~isExporting: bool, ~isProjectLoading: bool) => {
  React.useEffect2(() => {
    let bodyClasses = Dom.classList(Dom.documentBody)
    if isExporting {
      bodyClasses->Dom.ClassList.add("export-mode")
    } else {
      bodyClasses->Dom.ClassList.remove("export-mode")
    }
    if isProjectLoading {
      bodyClasses->Dom.ClassList.add("project-load-mode")
    } else {
      bodyClasses->Dom.ClassList.remove("project-load-mode")
    }
    None
  }, (isExporting, isProjectLoading))
}

let useInitComplete = (~dispatch: action => unit) => {
  React.useEffect0(() => {
    Logger.debug(~module_="App", ~message="InnerApp Mounted - DISPATCHING_INIT_COMPLETE", ())
    dispatch(DispatchAppFsmEvent(InitializeComplete))
    None
  })
}

@val external bootWindowDict: Dict.t<JSON.t> = "window"

let bootNote = (row: string) => {
  let rows = switch Dict.get(bootWindowDict, "__BOOTDBG__") {
  | Some(JSON.Array(items)) => items
  | _ => []
  }
  ignore(Array.push(rows, JSON.String(row)))
  Dict.set(bootWindowDict, "__BOOTDBG__", JSON.Array(rows))
}

let restoredDraft = (): bool =>
  %raw(`typeof window !== 'undefined' && window.__VTB_RESTORED_DRAFT__ === true`)

let restoreNewerLocalDraft = (
  ~sessionId: string,
  ~lastSync: option<float>,
  ~getContentSignature: unit => string,
  ~draftSignature: option<string>,
  ~dispatch,
) => {
  let _ = ignore(dispatch)
  let _ =
    PersistenceLayer.recovery()->Promise.then(recovery => {
      let draftMs = switch recovery {
      | Some(s) => Belt.Float.toString(s.timestamp)
      | None => "none"
      }
      bootNote(
        "sync=" ++
        (switch lastSync {
        | Some(v) => Belt.Float.toString(v)
        | None => "none"
        }) ++
        " draft=" ++ draftMs ++
        " proj=" ++ LastServerSync.draftProjectId()->Option.getOr("none") ++
        " boot=" ++ sessionId,
      )
      switch (recovery, lastSync) {
      /* No recorded sync is not "cannot compare" - a first session on flaky
         wifi has no baseline and its draft is still the only copy of the work.
         Only a baseline that is genuinely newer than the draft wins. */
      /* A draft is only worth telling the person about when it is more than
         newer: opening a project writes a draft, so the timestamp alone is
         always newer and would cry wolf on every clean load. It has to hold
         different work than what the server returned. */
      | (Some(session), _)
        if DraftRestoreDecision.shouldWarn(
          ~lastSync,
          ~draftTimestamp=session.timestamp,
          ~draftProjectId=LastServerSync.draftProjectId(),
          ~sessionId,
          ~draftSignature,
          ~currentSignature=getContentSignature(),
        ) =>
        /* DISABLED - the payload from checkRecovery does not reconstruct into
           scenes. Dispatching it replaced a live project with an empty one:
           the viewer kept showing the tour, the inventory came back with zero
           active scenes, and the autosave went quiet because it had nothing to
           save. That is a worse bug than the one this fixes, so the dispatch
           stays off until the draft is decoded the way the load flow decodes a
           project. The comparison above is kept because it is right. */
        /* The draft exists, belongs to this project and is newer than what the
           server gave us - and it cannot be applied yet. Say so: the badge must
           not report a saved project over work that was left behind. */
        if restoredDraft() {
          /* The draft was applied on this boot through the load path, so the
             notice has done its job: the work is in the tour. Clear both the
             notice and the draft, or the next open warns about work that is
             already on screen. */
          SaveStatus.setDraftNotRestored(false)
          PersistenceLayer.clearSession()
          LastServerSync.clearDraft()
          PendingDraftRestore.clearSlot()
          /* The work is on screen but not on the server. Applying it through the
             load path marked intent clean - that is the rule in SaveIntent - so
             say it out loud here and push it, or the badge would call a restored
             edit saved while a fresh tab still shows the server's older copy. */
          SaveIntent.applyFromElsewhere()
          /* flushNow writes the local copy; requestRetry wakes the server sync,
             which sends because intent is dirty. Both, in that order: the device
             keeps a copy and the server gets the work. */
          PersistenceLayer.flushNow(
            ~state=AppStateBridge.getState(),
            ~reason="restored-draft",
          )
          SaveStatus.requestRetry()
          bootNote("RESTORED the draft from this device and queued it to save")
        } else {
          SaveStatus.setDraftNotRestored(true)
          bootNote("WOULD-RESTORE but the payload is not loadable - see #402")
        }
      | _ => ()
      }
      Promise.resolve()
    })
  ()
}

let useBootProject = (
  ~bootProjectData: option<JSON.t>,
  ~bootProjectSessionId: option<string>,
  ~bootProjectLabel: option<string>,
  ~bootProjectUpdatedAt: option<string>,
  ~loadSavedProject: (~sessionId: string, ~projectData: JSON.t, ~label: string) => Promise.t<unit>,
  ~bootLastSyncAt: option<float>,
  ~getContentSignature: unit => string,
  ~bootDraftSignature: option<string>,
  ~dispatch: Actions.action => unit,
) => {
  React.useEffect3(() => {
    switch (bootProjectData, bootProjectSessionId) {
    | (Some(projectData), Some(sessionId)) =>
      let _ = %raw(
        "((w) => { w.__VTB_BOOT_PROJECT_DATA__ = undefined; w.__VTB_BOOT_PROJECT_SESSION_ID__ = undefined; w.__VTB_BOOT_PROJECT_LABEL__ = undefined; })(window)"
      )
      /* The version comes with the project, from the same response that
         delivered it. A second request can always return a version this tab
         never rendered - that is how a second tab adopted the first tab's write
         and overwrote it without a word. */
      switch bootProjectUpdatedAt {
      | Some(updatedAt) => ServerVersion.record(~sessionId, ~updatedAt)
      | None => ServerVersionHydrate.hydrate(~sessionId)->ignore
      }
      loadSavedProject(
        ~sessionId,
        ~projectData,
        ~label=bootProjectLabel->Option.getOr("saved tour"),
      )
      ->Promise.then(_ => {
        clearBuilderBootState()
        restoreNewerLocalDraft(
          ~sessionId,
          ~lastSync=bootLastSyncAt,
          ~getContentSignature,
          ~draftSignature=bootDraftSignature,
          ~dispatch,
        )
        Promise.resolve()
      })
      ->Promise.catch(_ => {
        clearBuilderBootState()
        Promise.resolve()
      })
      ->ignore
    | _ => ()
    }
    None
  }, (bootProjectData, bootProjectSessionId, bootProjectLabel))
}

/* The whole project state on window is a debug convenience, not something a
   person's browser should carry: any script on the page can read every scene,
   label and asset. Debug builds keep it, and so does a local run, because the
   browser suite drives the app through it - a real host does not. */
let stateExposureAllowed = () =>
  Constants.enableStateInspector() ||
  %raw(
    `(() => { try { const h = window.location.hostname; return h === 'localhost' || h === '127.0.0.1' } catch (_) { return false } })()`
  )

let useExposeState = (~state: state) => {
  React.useEffect1(() => {
    if stateExposureAllowed() {
      let _ = %raw("((s) => { window.__RE_STATE__ = s })(state)")
    }
    None
  }, [state])
}

let useExposeLifecycleBridges = () => {
  React.useEffect0(() => {
    let _ = %raw("(isBusyFn, evaluateFn) => {
      window.OperationLifecycle = {
        isBusy: (opts) => {
          const t = opts ? opts.type : undefined;
          const s = opts ? opts.scope : undefined;
          return isBusyFn(t, s, undefined);
        }
      };
      window.Capability = {
        evaluate: (opts) => {
           return evaluateFn(opts.capability, opts.appMode, opts.operations);
        }
      };
    }")(OperationLifecycle.isBusy, Capability.Policy.evaluate)
    None
  })
}
