// @efficiency-role: state-hook
open Types
open Actions
open ReBindings

@val external setTimeoutMs: (unit => unit, int) => int = "setTimeout"
@val external clearTimeoutMs: int => unit = "clearTimeout"
@val @scope("document") external documentVisibilityState: string = "visibilityState"
@val external jsonStringify: JSON.t => string = "JSON.stringify"

type cadencePolicy = {
  idleDelayMs: int,
  burstDelayMs: int,
  maxStalenessMs: int,
  burstThreshold: int,
}

type syncRefs = {
  snapshotTimeoutRef: React.ref<option<int>>,
  lastSnapshotRevisionRef: React.ref<int>,
  lastAssetSyncSignatureRef: React.ref<string>,
  latestStateRef: React.ref<state>,
  dirtySinceMsRef: React.ref<float>,
  lastChangeAtMsRef: React.ref<float>,
  lastServerSyncAtMsRef: React.ref<float>,
  burstChangeCountRef: React.ref<int>,
  syncInFlightRef: React.ref<bool>,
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

let maxAutomaticRetries = 20

/* Whether the flush on hide can ask for keepalive.

   Keepalive has a body limit of about 64KB. A payload past it is still sent -
   this flush is the last chance the tab has to reach the server - just as an
   ordinary fetch, which the browser may cancel with the document. Sending
   nothing would be a silent drop, and it would hit hardest on the biggest
   tours, which are the ones a person least wants to lose. */
let flushKeepaliveFor = (projectData: JSON.t): bool =>
  String.length(jsonStringify(projectData)) < 60000

let boolInt = b => b ? 1 : 0

let useScheduledServerAutosave = (
  ~state: state,
  ~isProjectLoading: bool,
  ~bootBlocked: bool,
  ~dispatch: action => unit,
  ~refs: syncRefs,
  ~cadencePolicy: PersistencePreferences.snapshotCadence => cadencePolicy,
  ~canSyncToServer: unit => bool,
  ~localAssetSyncSignature: state => string,
) => {
  /* A save that failed has to be able to come back on its own. The sync effect
     below is keyed on these counters, so bumping one re-runs it and the save is
     attempted again; the events that mean "the connection is back" or "the
     person is looking again" bump the second one, which is the common case:
     the wifi returns while nobody is typing. */
  let (retryTick, setRetryTick) = React.useState(() => 0)
  React.useEffect0(() => {
    let unsubscribe = SaveStatus.subscribeRetry(() => setRetryTick(tick => tick + 1))
    Some(unsubscribe)
  })

  let (retryAfterFailureTick, setRetryAfterFailureTick) = React.useState(() => 0)
  let failureRetriesRef = React.useRef(0)

  React.useEffect0(() => {
    let retryNow = (_event: Dom.event) => {
      if SaveStatus.isFailed(SaveStatus.get()) {
        setRetryAfterFailureTick(tick => tick + 1)
      }
    }
    let onOnline = (event: Dom.event) => retryNow(event)
    let onVisibility = (event: Dom.event) => {
      if documentVisibilityState == "visible" {
        retryNow(event)
      }
    }
    DomBindings.Window.addEventListener("online", onOnline)
    DomBindings.Window.addEventListener("focus", retryNow)
    DomBindings.Window.addEventListener("visibilitychange", onVisibility)
    Some(
      () => {
        DomBindings.Window.removeEventListener("online", onOnline)
        DomBindings.Window.removeEventListener("focus", retryNow)
        DomBindings.Window.removeEventListener("visibilitychange", onVisibility)
      },
    )
  })

  React.useEffect5(() => {
    let prefs = PersistencePreferences.get()
    let activeScenes = SceneInventory.getActiveScenes(state.inventory, state.sceneOrder)
    let canUseServerAutosave = switch prefs.autosaveMode {
    | PersistencePreferences.Hybrid => true
    | PersistencePreferences.Off | PersistencePreferences.LocalOnly => false
    }
    let shouldSync =
      canUseServerAutosave &&
      canSyncToServer() &&
      Array.length(activeScenes) > 0 &&
      !isProjectLoading &&
      !bootBlocked

    let scheduleSync = (delayMs: int) => {
      switch refs.snapshotTimeoutRef.current {
      | Some(id) => clearTimeoutMs(id)
      | None => ()
      }
      let timeoutId = setTimeoutMs(() => {
        let syncState = refs.latestStateRef.current
        let latestScenes = SceneInventory.getActiveScenes(syncState.inventory, syncState.sceneOrder)
        if refs.syncInFlightRef.current || Array.length(latestScenes) == 0 {
          ()
        } else if SaveIntent.isDirty() {
          refs.syncInFlightRef.current = true
          SaveStatus.set(SaveStatus.Saving)
          let projectData = ProjectSystem.encodeProjectFromState(syncState)
          let syncPromise = switch syncState.sessionId {
          | Some(id) => Api.ProjectApi.syncSnapshot(~sessionId=id, ~projectData, ~origin=Auto)
          | None => Api.ProjectApi.syncSnapshot(~projectData, ~origin=Auto)
          }
          syncPromise
          ->Promise.then(
            result => {
              switch result {
              | Ok(syncResult) =>
                refs.lastSnapshotRevisionRef.current = syncState.structuralRevision
                SaveIntent.clear()
                failureRetriesRef.current = 0
                SaveStatus.set(SaveStatus.Saved)
                refs.lastServerSyncAtMsRef.current = Date.now()
                refs.dirtySinceMsRef.current = 0.0
                refs.burstChangeCountRef.current = 0
                let assetSignature = localAssetSyncSignature(syncState)
                if (
                  assetSignature != "" && assetSignature != refs.lastAssetSyncSignatureRef.current
                ) {
                  Api.ProjectApi.syncSnapshotAssets(
                    ~sessionId=syncResult.sessionId,
                    ~state=syncState,
                  )
                  ->Promise.then(
                    assetResult => {
                      switch assetResult {
                      | Ok(_) => refs.lastAssetSyncSignatureRef.current = assetSignature
                      | Error(_) => ()
                      }
                      Promise.resolve()
                    },
                  )
                  ->ignore
                }
                switch syncState.sessionId {
                | Some(_) => ()
                | None => dispatch(SetSessionId(syncResult.sessionId))
                }
              | Error(msg) =>
                /* A save that did not land must not look like one that did. */
                SaveStatus.set(SaveStatus.Failed(msg))
                /* And it has to try again on its own. The badge says "Not
                   saved" over a save nobody retries, which is the state a broker
                   closes the tab in: the wifi comes back while the tab sits
                   there and nothing asks the server again. Two automatic retries
                   with a pause between them, backing off, then the person's
                   Retry button; a successful save clears the count. */
                if failureRetriesRef.current < maxAutomaticRetries {
                  failureRetriesRef.current = failureRetriesRef.current + 1
                  let delayMs = switch failureRetriesRef.current {
                  | 1 => 5000
                  | 2 => 10000
                  | 3 => 20000
                  | _ => 30000
                  }
                  let _ = setTimeoutMs(
                    () => setRetryAfterFailureTick(tick => tick + 1),
                    delayMs,
                  )
                  ()
                }
              }
              refs.syncInFlightRef.current = false
              Promise.resolve()
            },
          )
          ->Promise.catch(
            _ => {
              refs.syncInFlightRef.current = false
              Promise.resolve()
            },
          )
          ->ignore
        }
      }, delayMs)
      refs.snapshotTimeoutRef.current = Some(timeoutId)
    }

    if !shouldSync {
      switch refs.snapshotTimeoutRef.current {
      | Some(id) =>
        clearTimeoutMs(id)
        refs.snapshotTimeoutRef.current = None
      | None => ()
      }
      None
    } else {
      let now = Date.now()
      if refs.dirtySinceMsRef.current == 0.0 {
        refs.dirtySinceMsRef.current = now
        refs.burstChangeCountRef.current = 1
      } else if now -. refs.lastChangeAtMsRef.current < 12000.0 {
        refs.burstChangeCountRef.current = refs.burstChangeCountRef.current + 1
      } else {
        refs.burstChangeCountRef.current = 1
      }
      refs.lastChangeAtMsRef.current = now

      let policy = cadencePolicy(prefs.snapshotCadence)
      let burstDelay = if refs.burstChangeCountRef.current >= policy.burstThreshold {
        policy.burstDelayMs
      } else {
        policy.idleDelayMs
      }
      let sinceLastSync = now -. refs.lastServerSyncAtMsRef.current
      let cooldownRemaining = intMax(0, 800 - sinceLastSync->Belt.Int.fromFloat)
      let maxStalenessRemaining = intMax(
        0,
        policy.maxStalenessMs - (now -. refs.dirtySinceMsRef.current)->Belt.Int.fromFloat,
      )
      let baseDelay = intMax(cooldownRemaining, burstDelay)
      let finalDelay = if maxStalenessRemaining == 0 {
        250
      } else {
        intMin(baseDelay, maxStalenessRemaining)
      }
      scheduleSync(finalDelay)
      Some(() => ())
    }
  }, (state.structuralRevision, isProjectLoading, bootBlocked, retryTick, retryAfterFailureTick))
}

let useFlushServerAutosave = (
  ~isProjectLoading: bool,
  ~bootBlocked: bool,
  ~dispatch: action => unit,
  ~refs: syncRefs,
  ~canSyncToServer: unit => bool,
  ~localAssetSyncSignature: state => string,
) => {
  React.useEffect3(() => {
    let flushServerAutosave = (_event: Dom.event) => {
      let prefs = PersistencePreferences.get()
      let canUseServerAutosave = switch prefs.autosaveMode {
      | PersistencePreferences.Hybrid => true
      | PersistencePreferences.Off | PersistencePreferences.LocalOnly => false
      }
      let flushState = refs.latestStateRef.current
      let activeScenes = SceneInventory.getActiveScenes(flushState.inventory, flushState.sceneOrder)
      if (
        canUseServerAutosave &&
        canSyncToServer() &&
        !refs.syncInFlightRef.current &&
        !isProjectLoading &&
        !bootBlocked &&
        Array.length(activeScenes) > 0 &&
        SaveIntent.isDirty()
      ) {
        let projectData = ProjectSystem.encodeProjectFromState(flushState)
        let flushKeepalive = flushKeepaliveFor(projectData)
        let syncPromise = switch flushState.sessionId {
        | Some(id) =>
          Api.ProjectApi.syncSnapshot(
            ~sessionId=id,
            ~projectData,
            ~origin=Auto,
            ~keepalive=flushKeepalive,
          )
        | None =>
          Api.ProjectApi.syncSnapshot(~projectData, ~origin=Auto, ~keepalive=flushKeepalive)
        }
        refs.syncInFlightRef.current = true
        SaveStatus.set(SaveStatus.Saving)
        syncPromise
        ->Promise.then(result => {
          switch result {
          | Ok(syncResult) =>
            refs.lastSnapshotRevisionRef.current = flushState.structuralRevision
            SaveIntent.clear()
            SaveStatus.set(SaveStatus.Saved)
            refs.lastServerSyncAtMsRef.current = Date.now()
            let assetSignature = localAssetSyncSignature(flushState)
            if assetSignature != "" && assetSignature != refs.lastAssetSyncSignatureRef.current {
              Api.ProjectApi.syncSnapshotAssets(~sessionId=syncResult.sessionId, ~state=flushState)
              ->Promise.then(
                assetResult => {
                  switch assetResult {
                  | Ok(_) => refs.lastAssetSyncSignatureRef.current = assetSignature
                  | Error(_) => ()
                  }
                  Promise.resolve()
                },
              )
              ->ignore
            }
            switch flushState.sessionId {
            | Some(_) => ()
            | None => dispatch(SetSessionId(syncResult.sessionId))
            }
          | Error(msg) => SaveStatus.set(SaveStatus.Failed(msg))
          }
          refs.syncInFlightRef.current = false
          Promise.resolve()
        })
        ->Promise.catch(_ => {
          refs.syncInFlightRef.current = false
          Promise.resolve()
        })
        ->ignore
      }
    }

    let onVisibilityChange = (event: Dom.event) => {
      if documentVisibilityState == "hidden" {
        flushServerAutosave(event)
      }
    }

    DomBindings.Window.addEventListener("pagehide", flushServerAutosave)
    DomBindings.Window.addEventListener("visibilitychange", onVisibilityChange)

    Some(
      () => {
        DomBindings.Window.removeEventListener("pagehide", flushServerAutosave)
        DomBindings.Window.removeEventListener("visibilitychange", onVisibilityChange)
      },
    )
  }, (isProjectLoading, bootBlocked, dispatch))
}
