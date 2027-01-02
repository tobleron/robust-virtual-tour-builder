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
  /* The session this tab took its save baseline from. Opening a tour is not an
     edit, so the baseline is taken once, on arrival. */
  baselineSessionRef: React.ref<option<string>>,
  /* The payload this tab last put on the server, as a string. Arriving at a
     tour and the state churn that follows a load must not count as a change, so
     an autosave compares the payload it would send with this before sending. */
  lastSentPayloadRef: React.ref<option<string>>,
  lastSnapshotRevisionRef: React.ref<int>,
  lastAssetSyncSignatureRef: React.ref<string>,
  latestStateRef: React.ref<state>,
  dirtySinceMsRef: React.ref<float>,
  lastChangeAtMsRef: React.ref<float>,
  lastServerSyncAtMsRef: React.ref<float>,
  burstChangeCountRef: React.ref<int>,
  syncInFlightRef: React.ref<bool>,
}

/* When the in-flight flag was set.
   The flag is cleared by the request's own then/catch, so a request that never
   settles - a queue paused by a 429, a promise nobody awaited - leaves it set and
   every later save bails at the timer: the app decides to save and never reaches
   the wire. One definition of "no request may run longer than this": the deadline
   the client already enforces, so the two cannot drift. */
let syncInFlightSinceMs: ref<float> = ref(0.0)

let markSyncInFlight = () => syncInFlightSinceMs := Date.now()
let clearSyncInFlight = () => syncInFlightSinceMs := 0.0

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
  let (retryTick, setRetryTick) = React.useState(() => 0)
  React.useEffect0(() => {
    let unsubscribe = SaveStatus.subscribeRetry(() => setRetryTick(tick => tick + 1))
    Some(unsubscribe)
  })

  let (retryAfterFailureTick, setRetryAfterFailureTick) = React.useState(() => 0)
  let failureRetriesRef = React.useRef(0)

  /* The normal case is a connection that comes back while nobody is typing:
     the wifi returns and the tab sits there. Waiting out a timer is not enough,
     so the events that mean "try again now" wake the sync as well. */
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

  /* Arriving at a saved tour is not an edit. The revision counter starts below
     any loaded state, so a tab that merely opened a project considered it
     unsaved and posted a snapshot, which advanced the server's version and made
     the tab that actually held the edit stale: "I opened it in another window
     to look" broke the first tab's next save. A tab that has never saved takes
     its baseline on arrival instead, and sends nothing until something changes.
     Work that has no session yet keeps creating one on its first autosave,
     which is how a fresh import reaches the server at all. */
  /* The baseline has to be taken when the tour is actually on screen, not when
     the session id changes. A tab that opens an existing tour learns its session
     before its scenes land, so an effect keyed on the session alone ran on an
     empty tour, took no baseline, and never ran again: the tab then compared the
     loaded revision against a baseline it never had, set Saving, and sat on
     "Unsaved changes" forever while sending nothing. The scene count is part of
     the trigger so the baseline lands with the scenes. */
  React.useEffect3(() => {
    if !isProjectLoading && refs.lastSnapshotRevisionRef.current < 0 {
      switch state.sessionId {
      | Some(_)
        if Array.length(SceneInventory.getActiveScenes(state.inventory, state.sceneOrder)) > 0 =>
        refs.baselineSessionRef.current = state.sessionId
        refs.lastSnapshotRevisionRef.current = state.structuralRevision
        refs.lastSentPayloadRef.current = Some(
          jsonStringify(ProjectSystem.encodeProjectFromState(state)),
        )
        SaveStatus.set(SaveStatus.Saved)
      | _ => ()
      }
    }
    None
  }, (
    state.sessionId,
    isProjectLoading,
    Array.length(SceneInventory.getActiveScenes(state.inventory, state.sceneOrder)),
  ))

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

    /* The badge and this gate have to agree: a badge that says "saved" over a
       gate that is shut is a tab that cannot save and does not say so. Record
       the gate's inputs on every run so a spec can read why nothing was sent,
       instead of guessing from a count of requests. Bounded, and cheap. */
    let _ = %raw(`(function (g) {
      try {
        var w = window;
        var h = w.__VTB_SAVE_GATE__ || (w.__VTB_SAVE_GATE__ = []);
        h.push(g);
        if (h.length > 200) h.shift();
      } catch (e) {}
      return 0;
    })`)({
      "autosaveMode": canUseServerAutosave,
      "canSyncToServer": canSyncToServer(),
      "activeScenes": Array.length(activeScenes),
      "isProjectLoading": isProjectLoading,
      "bootBlocked": bootBlocked,
      "shouldSync": shouldSync,
      "dirty": SaveIntent.isDirty(),
      "sessionId": state.sessionId->Option.getOr(""),
    })

    /* An edit makes the work unsaved the moment it happens, not when the next
       sync starts. Without this the badge said "All changes saved" over a
       change that had not been sent yet.
       It has to ask intent, not the revision. Loading a tour moves the revision
       on its own - a scene activates, room names are normalised, a draft comes
       back - and a tab that had written nothing then sat on "Unsaved changes"
       forever, because the write path correctly sends nothing for a tab nobody
       touched. That is the badge telling a person their tour is at risk when it
       is not. */
    if shouldSync && SaveIntent.isDirty() {
      SaveStatus.set(SaveStatus.Saving)
    }

    let rec scheduleSync = (delayMs: int) => {
      switch refs.snapshotTimeoutRef.current {
      | Some(id) => clearTimeoutMs(id)
      | None => ()
      }
      let timeoutId = setTimeoutMs(() => {
        let syncState = refs.latestStateRef.current
        let latestScenes = SceneInventory.getActiveScenes(syncState.inventory, syncState.sceneOrder)
        /* The gate above records the inputs to the decision; this records them
           again at the moment the send is due, which is the only place a flag
           left set by an aborted request can be seen. A save that is decided and
           never sent has to say which of the three stopped it. */
        let _ = %raw(`(function (g) {
          try {
            var w = window;
            var h = w.__VTB_SAVE_TIMER__ || (w.__VTB_SAVE_TIMER__ = []);
            h.push(g);
            if (h.length > 100) h.shift();
          } catch (e) {}
          return 0;
        })`)({
          "inFlight": refs.syncInFlightRef.current,
          "scenes": Array.length(latestScenes),
          "dirty": SaveIntent.isDirty(),
          "delay": delayMs,
        })
        /* A flag older than the deadline is not a save in progress, it is a save
           that will never finish. Clearing it here both unblocks this pass and
           lets it send: the reschedule is the send itself, so the flag does not
           clear into silence. A repeated snapshot sync is the lesser harm against
           a rename that never lands. */
        if refs.syncInFlightRef.current && syncInFlightSinceMs.contents > 0.0 {
          let ageMs = Date.now() -. syncInFlightSinceMs.contents
          if ageMs > Belt.Int.toFloat(AuthenticatedClient.retryTotalDeadlineMs) {
            Logger.warn(
              ~module_="AppAutosave",
              ~message="STALE_SYNC_IN_FLIGHT",
              ~data=Some({
                "ageMs": ageMs,
                "deadlineMs": Belt.Int.toFloat(AuthenticatedClient.retryTotalDeadlineMs),
              }),
              (),
            )
            refs.syncInFlightRef.current = false
            clearSyncInFlight()
          }
        }
        if refs.syncInFlightRef.current || Array.length(latestScenes) == 0 {
          ()
        } else if SaveIntent.isDirty() {
          let projectData = ProjectSystem.encodeProjectFromState(syncState)
          refs.syncInFlightRef.current = true
        markSyncInFlight()
          markSyncInFlight()
          SaveStatus.set(SaveStatus.Saving)
          let baseUpdatedAt = ServerVersion.forSession(~sessionId=syncState.sessionId)
          let syncPromise = switch syncState.sessionId {
          | Some(id) =>
            Api.ProjectApi.syncSnapshot(
              ~sessionId=id,
              ~projectData,
              ~origin=Auto,
              ~baseUpdatedAt?,
            )
          | None => Api.ProjectApi.syncSnapshot(~projectData, ~origin=Auto)
          }
          syncPromise
          ->Promise.then(
            result => {
              switch result {
              | Ok(syncResult) =>
                refs.lastSnapshotRevisionRef.current = syncState.structuralRevision
                refs.lastSentPayloadRef.current = Some(jsonStringify(projectData))
                SaveIntent.clearIfUnchanged(
                  ~sentSignature=jsonStringify(projectData),
                  ~currentSignature=jsonStringify(
                    ProjectSystem.encodeProjectFromState(refs.latestStateRef.current),
                  ),
                )
                DraftRecord.clear(~projectId=syncResult.sessionId)
                LastServerSync.recordServerSignature(
                  ~sessionId=syncResult.sessionId,
                  ~signature=ProjectContentSignature.compute(syncState),
                )
                SaveStatus.setRestoredWork(false)
                refs.lastServerSyncAtMsRef.current = Date.now()
                ServerVersion.record(
                  ~sessionId=syncResult.sessionId,
                  ~updatedAt=syncResult.updatedAt,
                )
            LastServerSync.record(~sessionId=syncResult.sessionId)
                LastServerSync.record(~sessionId=syncResult.sessionId)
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
                      | Error(msg) => Api.ProjectApi.reportBackgroundSaveFailure(msg)
                      }
                      Promise.resolve()
                    },
                  )
                  ->ignore
                }
                Api.ProjectApi.clearBackgroundSaveFailure()
                failureRetriesRef.current = 0
                /* An edit made while this request was in flight is not in the
                   copy the server just took. The timer that would have sent it
                   found the request in flight and stood down, and a rename does
                   not move the structural revision the gate is keyed on, so
                   nothing would ever schedule it again: the edit sat on screen
                   as unsaved work until some unrelated change happened. Schedule
                   it now, with the same delay the gate would have used, and do
                   not let the badge call the tab saved over it. */
                if SaveIntent.isDirty() {
                  SaveStatus.set(SaveStatus.Saving)
                  scheduleSync(delayMs)
                } else {
                  SaveStatus.set(SaveStatus.Saved)
                }
                switch syncState.sessionId {
                | Some(_) => ()
                | None => dispatch(SetSessionId(syncResult.sessionId))
                }
              | Error(msg) =>
                /* The circuit breaker short-circuits before the network, so a
                   retry against an open breaker is not an attempt - it just
                   burns the ladder at a quarter second a go and then leaves the
                   tour unsaved and silent. Wait out the breaker's own cooldown
                   instead, and say what is actually happening. */
                let breakerOpen = String.includes(msg, "CircuitOpen")
                /* A refused write is not a failure to retry: the server holds
                   someone else's newer copy, and retrying the same base would
                   be refused again. The edit stays on screen and in the draft
                   until the person decides which version wins. */
                let conflict = String.includes(msg, "Status 409")
                if conflict {
                  SaveStatus.set(SaveStatus.Conflict)
                } else if breakerOpen {
                  SaveStatus.set(SaveStatus.Paused)
                } else {
                  SaveStatus.set(SaveStatus.Failed(msg))
                }
                /* The badge already says the change is not on the server, and
                   the conflict has its own two buttons. Announcing it again as
                   a background save failure was the third stacked message for
                   one refused write. */
                if !conflict {
                  Api.ProjectApi.reportBackgroundSaveFailure(msg)
                }
                /* "Not saved - retrying" has to be true. Two automatic retries
                   with a pause between them, then the person's Retry button is
                   the way back - and a successful save clears the count. */
                /* Keep trying while there is unsaved work. A failure that
                   gives up after a couple of attempts is not "retrying": an
                   outage that outlasts them leaves the tour unsaved and the
                   badge lying. The delay backs off to half a minute and stays
                   there, and the count is capped only so a dead server is not
                   hammered forever - ten minutes of tries covers a normal
                   outage and the person still has Retry after that. */
                if !conflict && failureRetriesRef.current < maxAutomaticRetries {
                  failureRetriesRef.current = failureRetriesRef.current + 1
                  let delayMs = if breakerOpen {
                    30000
                  } else {
                    switch failureRetriesRef.current {
                    | 1 => 5000
                    | 2 => 10000
                    | 3 => 20000
                    | _ => 30000
                    }
                  }
                  let _ = setTimeoutMs(
                    () => setRetryAfterFailureTick(tick => tick + 1),
                    delayMs,
                  )
                  ()
                }
              }
              refs.syncInFlightRef.current = false
          clearSyncInFlight()
              clearSyncInFlight()
              Promise.resolve()
            },
          )
          ->Promise.catch(
            _ => {
              refs.syncInFlightRef.current = false
          clearSyncInFlight()
              clearSyncInFlight()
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
      /* sinceLastSync is milliseconds since the last successful sync. On a
         fresh page it is the whole epoch, and Belt.Int.fromFloat wraps at 32
         bits - which came out negative and turned the 800ms cooldown into a
         ~45 second delay. That is why the first autosave after a reload sat on
         the staleness deadline instead of firing in seconds, and why a tour
         reopened from the server looked unsaved for three quarters of a
         minute. Compare in floats; only the small remainder is converted. */
      let sinceLastSync = now -. refs.lastServerSyncAtMsRef.current
      let cooldownRemaining = if sinceLastSync >= 800.0 {
        0
      } else if sinceLastSync <= 0.0 {
        800
      } else {
        800 - Belt.Int.fromFloat(sinceLastSync)
      }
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
        let baseUpdatedAt = ServerVersion.forSession(~sessionId=flushState.sessionId)
        let flushKeepalive = flushKeepaliveFor(projectData)
        let syncPromise = switch flushState.sessionId {
        | Some(id) =>
          Api.ProjectApi.syncSnapshot(
            ~sessionId=id,
            ~projectData,
            ~origin=Auto,
            ~baseUpdatedAt?,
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
            refs.lastSentPayloadRef.current = Some(jsonStringify(projectData))
            SaveIntent.clearIfUnchanged(
              ~sentSignature=jsonStringify(projectData),
              ~currentSignature=jsonStringify(
                ProjectSystem.encodeProjectFromState(refs.latestStateRef.current),
              ),
            )
            DraftRecord.clear(~projectId=syncResult.sessionId)
            LastServerSync.recordServerSignature(
              ~sessionId=syncResult.sessionId,
              ~signature=ProjectContentSignature.compute(flushState),
            )
            SaveStatus.setRestoredWork(false)
            refs.lastServerSyncAtMsRef.current = Date.now()
            ServerVersion.record(
              ~sessionId=syncResult.sessionId,
              ~updatedAt=syncResult.updatedAt,
            )
            LastServerSync.record(~sessionId=syncResult.sessionId)
            let assetSignature = localAssetSyncSignature(flushState)
            if assetSignature != "" && assetSignature != refs.lastAssetSyncSignatureRef.current {
              Api.ProjectApi.syncSnapshotAssets(~sessionId=syncResult.sessionId, ~state=flushState)
              ->Promise.then(
                assetResult => {
                  switch assetResult {
                  | Ok(_) => refs.lastAssetSyncSignatureRef.current = assetSignature
                  | Error(msg) => Api.ProjectApi.reportBackgroundSaveFailure(msg)
                  }
                  Promise.resolve()
                },
              )
              ->ignore
            }
            Api.ProjectApi.clearBackgroundSaveFailure()
            SaveStatus.set(SaveStatus.Saved)
            switch flushState.sessionId {
            | Some(_) => ()
            | None => dispatch(SetSessionId(syncResult.sessionId))
            }
          | Error(msg) =>
            SaveStatus.set(SaveStatus.Failed(msg))
            Api.ProjectApi.reportBackgroundSaveFailure(msg)
          }
          refs.syncInFlightRef.current = false
          clearSyncInFlight()
          Promise.resolve()
        })
        ->Promise.catch(_ => {
          refs.syncInFlightRef.current = false
          clearSyncInFlight()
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
