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

/* The boot note is read by a person and by a spec; sixty characters of a
   signature is enough to say "same work" or "different work". */
let shortSig: string => string = %raw(`function (s) {
  return typeof s === 'string' ? s.slice(0, 60) : '';
}`)

let bootNote = (row: string) => {
  let rows = switch Dict.get(bootWindowDict, "__BOOTDBG__") {
  | Some(JSON.Array(items)) => items
  | _ => []
  }
  ignore(Array.push(rows, JSON.String(row)))
  Dict.set(bootWindowDict, "__BOOTDBG__", JSON.Array(rows))
}

let restoreNewerLocalDraft = (
  ~sessionId: string,
  ~lastSync: option<float>,
  ~getContentSignature: unit => string,
  ~_draftSignature: option<string>,
  ~bootDraftRecord: option<DraftRecord.t>,
  ~dispatch,
) => {
  let _ = ignore(dispatch)
  /* Counted before the recovery promise is awaited, so "a person edited since
     this load started" is answered by a counter that only person actions move -
     not by SaveIntent.isDirty, which the restore and the load both set for their
     own reasons and which made an earlier version of this guard skip a
     legitimate restore. */
  let personEditsAtBoot = SaveIntent.personEditCount()
  /* Boot is the one moment the records can be swept without racing a write. */
  DraftRecord.prune()
  let _ =
    PersistenceLayer.recovery()->Promise.then(recovery => {
      let draftMs = switch recovery {
      | Some(s) => Belt.Float.toString(s.timestamp)
      | None => "none"
      }
      let recordMs = switch bootDraftRecord {
      | Some(r) => Belt.Float.toString(r.savedAt) ++ "/" ++ r.projectId
      | None => "no-record"
      }
      let recordSig = switch bootDraftRecord {
      | Some(r) => shortSig(r.signature)
      | None => "no-record"
      }
      let currentSig = shortSig(getContentSignature())
      bootNote(
        "recordSig=" ++ recordSig ++ " currentSig=" ++ currentSig ++ " " ++
        "sync=" ++
        (switch lastSync {
        | Some(v) => Belt.Float.toString(v)
        | None => "none"
        }) ++
        " draft=" ++ draftMs ++
        " record=" ++ recordMs ++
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
          ~record=bootDraftRecord,
          ~lastSync,
          ~sessionId,
          ~currentSignature=getContentSignature(),
        ) =>
        /* The draft is never dispatched straight into the reducer. That path
           replaced a live project with an empty one: the viewer kept showing the
           tour, the inventory came back with zero active scenes, and the
           autosave went quiet because it had nothing to save. Instead it is
           staged and handed to the boot path, which runs it through
           normalizeProjectDataForBuilder - the same function the server payload
           goes through - so the load flow decodes a draft exactly as it decodes
           a saved project. The rule for anything that loads a project: it must
           be decoded the way the load flow decodes one, and the load flow is
           src/index.js:80 (staged draft) and src/index.js:126 (server payload).
           Nothing dispatches LoadProject with a payload it has not decoded that
           way. */
        /* The draft exists, belongs to this project and is newer than what the
           server gave us - and it cannot be applied yet. Say so: the badge must
           not report a saved project over work that was left behind. */
        /* Three conditions decide whether this can be put back without asking:
           the record belongs to this project, the base version it was written
           against is still the version the server has (nothing else moved, so
           this copy is the only copy of the work), and every image it refers to
           resolves as an image. Anything else keeps the notice and the person's
           choice, which is where this started. */
        let currentVersion = ServerVersion.get(~sessionId)
        switch bootDraftRecord {
        | Some(record)
          if record.baseVersion != "" &&
            (switch currentVersion {
            | Some(version) => version == record.baseVersion
            | None => false
            }) =>
          PendingDraftRestore.assetsResolve(~sessionId, ~projectData=session.projectData)
          ->Promise.then(allAssetsResolve => {
            /* Advisory, not fatal. A draft whose image has not uploaded yet is
               still the only copy of the person's work, and the viewer already
               says "this panorama is missing" honestly when a scene image fails
               to load (ViewerMissingImages marks the url and the card renders).
               Discarding a whole edit because one room's photo is not on the
               server yet loses typed work to protect a file that will arrive -
               and it fires in the ordinary case, not just the exotic one. */
            /* Applying a staged draft means reloading the page, and a reload
               throws away anything a person typed since the project appeared.
               That is how a rename on a reopened project vanished with the
               intent already clean. Work a person made after this load is newer
               than a draft written before it, so the draft loses. */
            if SaveIntent.personEditedSince(personEditsAtBoot) {
              bootNote(
                "RESTORE skipped: a person edited after this load, and reloading would discard it",
              )
            } else {
              PendingDraftRestore.stage(
                ~projectId=sessionId,
                ~baseVersion=record.baseVersion,
                ~projectData=session.projectData,
              )
              bootNote(
                if allAssetsResolve {
                  "RESTORE staged: same base, assets resolve"
                } else {
                  "RESTORE staged: same base, some images unresolved (the viewer marks them)"
                },
              )
              PendingDraftRestore.reload()
            }
            Promise.resolve()
          })
          ->ignore
        | _ =>
          SaveStatus.setDraftNotRestored(true)
          bootNote("draft kept: the server moved past the draft's base")
        }
      | _ => ()
      }
      /* The decision has run, whichever way it went. The badge uses this to
         tell "not decided yet" from "decided, nothing to warn about". */
      SaveStatus.markDraftDecisionDone()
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
  ~bootDraftRecord: option<DraftRecord.t>,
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
      /* This is where the project this tab asked for is applied, and it is the
         request's own moment: the fetch was issued before the app mounted. The
         mark used to be written only in the window hook App.res registers, which
         this path never goes through, so the timing rule was never armed on a
         reload and the arriving copy cleared the person's edit. */
      SaveIntent.markLoadRequest(~caller="boot-effect")
      loadSavedProject(
        ~sessionId,
        ~projectData,
        ~label=bootProjectLabel->Option.getOr("saved tour"),
      )
      ->Promise.then(_ => {
        clearBuilderBootState()
        /* Work that came back from this device is work the server does not have
           yet: mark it unsaved through the guarded door and wake the save, so it
           is pushed rather than only displayed. */
        if PendingDraftRestore.restoredWorkFlag() {
          SaveIntent.applyFromElsewhere()
          SaveStatus.setRestoredWork(true)
          SaveStatus.requestRetry()
          bootNote("restored work marked unsaved and the save woken")
        }
        restoreNewerLocalDraft(
          ~sessionId,
          ~lastSync=bootLastSyncAt,
          ~getContentSignature,
          ~_draftSignature=bootDraftSignature,
          ~bootDraftRecord,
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

/* __RE_STATE__ carries the project state as it is held in memory, and its
   inventory is a Belt map: a red-black tree of {k, v, h, l, r} nodes. A test
   that reads `inventory[sceneId]` gets undefined, and undefined reads exactly
   like "this scene has no floor" - which is what the floor test reported for
   weeks while the app was putting every uploaded scene on ground. This
   publishes the same inventory flattened to what a test asks for: one entry
   per scene, in scene order, with the fields the suite checks. */
let useExposeScenes = (~state: state) => {
  React.useEffect1(() => {
    if stateExposureAllowed() {
      let _ = %raw(`((s) => {
        try {
          const root = s.inventory || null;
          const walk = (id) => {
            let node = root;
            while (node && typeof node === 'object') {
              if (node.k === id) return node.v;
              node = id < node.k ? node.l : node.r;
            }
            return undefined;
          };
          window.__VTB_SCENES__ = (s.sceneOrder || []).map((id) => {
            const entry = walk(id);
            const scene = (entry && entry.scene) || {};
            return {
              id,
              name: scene.name,
              floor: scene.floor,
              label: scene.label,
              category: scene.category,
              sequenceId: scene.sequenceId,
              /* Counted, not carried: a test that wants to know a link survived
                 asks how many there are, and the links themselves stay private. */
              hotspots: Array.isArray(scene.hotspots) ? scene.hotspots.length : 0,
            };
          });
        } catch (e) {
          window.__VTB_SCENES__ = null;
        }
      })(state)`)
    }
    None
  }, [state])
}

/* Whether repeated failures have opened a circuit is a fact about the app's
   behaviour, and a test that wants to assert it needs to read it rather than
   infer it from a toast that may have already faded. getSnapshots already
   serves the diagnostics panel; this publishes the same list, gated like the
   other test-facing exposures. */
let useExposeCircuitBreakers = () => {
  React.useEffect0(() => {
    if stateExposureAllowed() {
      let _ = %raw(`(snapshots) => {
        window.__VTB_BREAKERS__ = () => snapshots();
      }`)(CircuitBreakerRegistry.getSnapshots)
    }
    None
  })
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
