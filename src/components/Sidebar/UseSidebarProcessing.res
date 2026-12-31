open ReBindings

@scope(("window", "location")) @val external reload: unit => unit = "reload"

let reloadPage = () => {
  /* "Load theirs" means the person chose the server's copy. Clear the local
     autosave first: without this the reload restores the draft that was just
     discarded and the badge keeps saying the work is not saved, over a project
     the person explicitly picked. */
  PersistenceLayer.discardLocalCopy()
  reload()
}

/* Which scenes are on screen, as one string: a different set of rooms means a
   different project arrived, however the slice was rebuilt. */
let scenesKey = (sceneSlice: AppContext.sceneSlice): string =>
  sceneSlice.scenes->Belt.Array.map(scene => scene.id)->Array.join(",")

@val external setIntervalMs: (unit => unit, int) => int = "setInterval"
@val external clearIntervalMs: int => unit = "clearInterval"

/* The name that is actually on screen, if the field is there and usable. */
let screenTourName: unit => string = %raw(`function () {
  try {
    var el = document.getElementById('project-name-input');
    if (!el || el.disabled || typeof el.value !== 'string') return '';
    return el.value;
  } catch (e) { return ''; }
}`)

let useTourNameSync = (sceneSlice: AppContext.sceneSlice, dispatch: AppContext.dispatch) => {
  let (localTourName, setLocalName) = React.useState(() => sceneSlice.tourName)
  /* Recorded so a load that overwrites a person's typing can be read instead of
     guessed at: every mount, every project replacement and every adoption from
     state, with both names. Bounded, cheap, and it is what the load-window spec
     reads when it fails. */
  let note: (string, string, string) => unit = (kind, actual, local) =>
    ignore(%raw(`(function (e) {
      try {
        var w = window;
        var h = w.__VTB_NAME_FIELD__ || (w.__VTB_NAME_FIELD__ = []);
        h.push(e);
        if (h.length > 200) h.shift();
      } catch (err) {}
      return 0;
    })`)({"kind": kind, "actual": actual, "local": local}))
  let mountCount = React.useRef(0)
  React.useEffect0(() => {
    mountCount.current = mountCount.current + 1
    note("mount#" ++ Belt.Int.toString(mountCount.current), sceneSlice.tourName, "")
    None
  })

  let expectedTourName = React.useRef(sceneSlice.tourName)
  /* The last name the project itself reported. When it changes without the
     field changing, something replaced the project - a load, a restored draft,
     an undo - and the field has to follow it. Without this the debounce below
     pushed the old name back into the project that had just arrived, which is
     how a restored draft lost its name. */
  let lastStateTourName = React.useRef(sceneSlice.tourName)
  /* Whether the field holds typing the project has not taken yet. A name that
     arrives from elsewhere (an Exif import, a background save) must not eat it,
     but a whole new project arriving has to win - the typing belonged to the
     project that just left. */
  let dirty = React.useRef(false)
  /* The name the person typed that the project has not taken yet. Held across a
     load: a load applies the project's own name when it lands, and that used to
     overwrite both the field and the state the typing had just reached, so the
     field and the project took turns and the save never settled. While this is
     set and the project's name is not it, the typing wins and is pushed again. */
  let heldTyping = React.useRef(None: option<string>)
  let lastScenes = React.useRef(scenesKey(sceneSlice))
  let setLocalTourName = (next: string) => {
    note("typed", sceneSlice.tourName, next)
    dirty.current = true
    heldTyping.current = Some(next)
    setLocalName(_ => next)
  }

  /* The field is a controlled input. A keystroke that lands on a node the load is
     replacing never reaches React's change handler, and the next render writes the
     project's name back over the DOM value - so the typing is gone before any
     effect or poll can read it, which is why two earlier fixes did nothing. This
     records the keystroke where it happens, at the document level, and calls the
     same setter the field's own change handler calls: one source of truth, the
     field stays controlled, and the listener never writes the field's value. */
  let onNativeInput = React.useRef((value: string) => ignore(value))
  onNativeInput.current = (value: string) => setLocalTourName(value)
  React.useEffect0(() => {
    let _ = %raw(`(function (handler) {
      try {
        window.__VTB_NAME_ON_INPUT__ = handler;
        if (window.__VTB_NAME_CAPTURE_INSTALLED__) return;
        window.__VTB_NAME_CAPTURE_INSTALLED__ = true;
        document.addEventListener('input', function (e) {
          try {
            var t = e.target;
            if (t && t.id === 'project-name-input' && typeof t.value === 'string' && window.__VTB_NAME_ON_INPUT__) {
              window.__VTB_NAME_ON_INPUT__(t.value);
            }
          } catch (err) {}
        }, true);
      } catch (err) {}
    })`)(onNativeInput.current)
    None
  })

  React.useEffect2(() => {
    let actual = sceneSlice.tourName
    let local = localTourName
    let expected = expectedTourName.current

    let scenesKey = scenesKey(sceneSlice)
    let projectReplaced = scenesKey != lastScenes.current
    lastScenes.current = scenesKey
    switch heldTyping.current {
    | Some(pending) if pending != actual =>
      /* The person typed a name and the project's name has moved underneath it -
         a load applying its own name as it lands. The typing belongs to the
         project being loaded, so the field keeps it and it is pushed again; the
         project's name is not adopted over it. Clearing happens below, once the
         project reports the name the person typed. */
      note("held-typing", actual, pending)
      lastStateTourName.current = actual
      expectedTourName.current = pending
      if local != pending {
        setLocalName(_ => pending)
      }
    | _ =>
      heldTyping.current = None
    if projectReplaced {
      note("projectReplaced", actual, local)
      /* A different set of rooms is not always a different project: an upload
         landing, a rename pass or a reorder changes the key while the project
         and its name stay put. The name the project reports has not moved, so
         typing in the field belongs to the project still on screen, and
         resetting the field here threw it away - a name typed in the window an
         upload opens was replaced by the auto-generated one. */
      /* The condition this branch used to rely on - the project's name has not
         moved and the field is dirty - cannot be true during a load: a load always
         moves the name from the placeholder to the project's own, and keystrokes
         that land on a node being replaced never reach the change handler, so the
         field is dirty only if they did. Read the screen instead: a value that is
         neither the name that just arrived nor the name the project had before it
         is the person's typing, and it is held rather than reset. */
      let onScreen = screenTourName()
      let looksTyped =
        onScreen != "" && onScreen != actual && onScreen != expected
      if looksTyped {
        note("projectReplaced-held-screen", actual, onScreen)
        heldTyping.current = Some(onScreen)
        expectedTourName.current = onScreen
      } else if actual == expected && dirty.current {
        note("projectReplaced-kept-typing", actual, local)
      } else {
      dirty.current = false
      lastStateTourName.current = actual
      expectedTourName.current = actual
      if local != actual {
        setLocalName(_ => actual)
      }
      dirty.current = false
      }
    } else if actual != lastStateTourName.current {
      note("adopted", actual, local)
      lastStateTourName.current = actual
      expectedTourName.current = actual
      if !dirty.current && local != actual {
        Logger.debug(
          ~module_="Sidebar",
          ~message="TOUR_NAME_ADOPTED_FROM_STATE",
          ~data=Some({"actual": actual, "local": local}),
          (),
        )
        setLocalName(_ => actual)
        dirty.current = false
      }
    } else if local == expected && actual != expected {
      Logger.debug(
        ~module_="Sidebar",
        ~message="SYNC_TOUR_NAME_FROM_STATE",
        ~data=Some({"actual": actual, "local": local, "expected": expected}),
        (),
      )
      setLocalName(_ => actual)
      expectedTourName.current = actual
      dirty.current = false
    }
    }
    None
  }, (sceneSlice.tourName, localTourName))

  React.useEffect1(() => {
    let timerId = ReBindings.Window.setTimeout(() => {
      /* Only push a name the person typed into the project that is on screen.
         A project that arrives under the field is caught above, where a changed
         set of rooms resets the field and clears this flag - so the flag, not a
         comparison against the last name the project reported, is what says the
         typing belongs to the project now open. The comparison dropped real
         edits: a restored boot reports the draft's name and then the server's,
         the field follows to the server's name, and every later keystroke was
         discarded as belonging to a project that had left. Nothing was saved,
         and the badge still said "All changes saved". */
      note(
        "debounce",
        sceneSlice.tourName,
        localTourName ++ "|dirty=" ++ (dirty.current ? "1" : "0"),
      )
      if localTourName != sceneSlice.tourName && dirty.current {
        note("dispatched", sceneSlice.tourName, localTourName)
        expectedTourName.current = localTourName
        dispatch(Actions.SetTourName(localTourName))
      }
    }, 300)
    Some(() => ReBindings.Window.clearTimeout(timerId))
  }, [localTourName])

  /* A name is taken when the person leaves the field, not only from keystrokes.
     A keystroke can be lost - the field is re-rendered as the load settles, and
     an input event that lands on a node being replaced never reaches React, so
     the text is on screen and the project never hears about it. Leaving the
     field is the moment the person's intent is unambiguous, so the value that is
     actually in the field is pushed then, whatever the keystrokes did. */
  let commitTourName = (name: string) => {
    note("commit", sceneSlice.tourName, name)
    if name != sceneSlice.tourName {
      dirty.current = false
      heldTyping.current = Some(name)
      expectedTourName.current = name
      setLocalName(_ => name)
      dispatch(Actions.SetTourName(name))
    }
  }

  /* Correctness does not depend on a keystroke event arriving. The field is
     re-rendered as the load settles and an input event can land on a node being
     replaced, so the value on screen can differ from the project's name with
     nothing marked dirty - and a save would then carry the old name while the
     person looks at the new one. So the project follows the screen: while the
     field holds a name the project does not have, it is taken. Blur only gets it
     in sooner. */
  let commitRef = React.useRef((_: string) => ())
  commitRef.current = commitTourName
  React.useEffect0(() => {
    let tick = () => {
      let onScreen = screenTourName()
      /* commitTourName no-ops when the project already has this name. */
      if onScreen != "" {
        commitRef.current(onScreen)
      }
    }
    let id = setIntervalMs(tick, 400)
    Some(() => clearIntervalMs(id))
  })

  (localTourName, setLocalTourName, commitTourName)
}

let useProcessingState = (fileInputRef: React.ref<Nullable.t<Dom.element>>) => {
  let ops = OperationLifecycle.useOperations()

  let isCriticalProgressType = (type_: OperationLifecycle.operationType) =>
    switch type_ {
    | Upload
    | Teaser
    | Export
    | ProjectLoad
    | ProjectSave => true
    | Navigation
    | Simulation
    | ThumbnailGeneration
    | SceneLoad
    | Unknown(_) => false
    }

  // Find active operation to display
  // Priority: Blocking > Ambient (latest started)
  let activeOp = React.useMemo1(() => {
    let relevantOps = ops->Belt.Array.keep(t => {
      let statusEligible = switch t.status {
      | Active(_) | Paused => true
      | Idle | Completed(_) | Failed(_) | Cancelled => false
      }
      statusEligible && isCriticalProgressType(t.type_)
    })

    let blocking =
      relevantOps
      ->Belt.Array.keep(t => t.scope == Blocking)
      ->Belt.SortArray.stableSortBy((a, b) => compare(b.startedAt, a.startedAt))
      ->Belt.Array.get(0)

    switch blocking {
    | Some(op) => Some(op)
    | None =>
      relevantOps
      ->Belt.Array.keep(t => t.scope == Ambient)
      ->Belt.SortArray.stableSortBy((a, b) => compare(b.startedAt, a.startedAt))
      ->Belt.Array.get(0)
    }
  }, [ops])

  let activeOpRef = React.useRef(activeOp)
  React.useEffect1(() => {
    activeOpRef.current = activeOp
    None
  }, [activeOp])

  let (procState, setProcState) = React.useState(_ =>
    {
      "active": false,
      "progress": 0.0,
      "message": "",
      "phase": "",
      "error": false,
      "onCancel": () => (),
      "cancellable": false,
      "eta": (None: option<string>),
    }
  )

  // Ref to track if we should hide
  let isVisible = React.useRef(false)
  let visibilityTimer = React.useRef(None)
  let (forceUpdate, setForceUpdate) = React.useState(_ => 0)

  React.useEffect2(() => {
    // Clear previous timer
    visibilityTimer.current->Option.forEach(id => ReBindings.Window.clearTimeout(id))
    visibilityTimer.current = None

    switch activeOp {
    | Some(op) =>
      let now = Date.now()
      let elapsed = now -. op.startedAt
      let threshold = op.visibleAfterMs->Int.toFloat

      let shouldBeVisible = switch op.status {
      | Failed(_) => true
      | Completed(_) =>
        // Only show completed if it ran longer than threshold
        let duration = op.updatedAt -. op.startedAt
        duration >= threshold
      | Active(_) | Paused => elapsed >= threshold
      | Cancelled | Idle => false
      }

      // Schedule visibility check if active but not yet visible
      if !shouldBeVisible {
        switch op.status {
        | Active(_) | Paused =>
          let remaining = threshold -. elapsed
          if remaining > 0.0 {
            let id = ReBindings.Window.setTimeout(() => {
              setForceUpdate(prev => prev + 1)
            }, remaining->Float.toInt + 10)
            visibilityTimer.current = Some(id)
          }
        | _ => ()
        }
      }

      if shouldBeVisible {
        let (progress, message, error, active) = switch op.status {
        | Active({progress, message}) => (progress, message->Option.getOr(""), false, true)
        | Paused => (0.0, "Paused", false, true)
        | Completed({result}) => (100.0, result->Option.getOr("Done"), false, true)
        | Failed({error}) => (0.0, error, true, true)
        | Cancelled => (0.0, "Cancelled", false, false)
        | Idle => (0.0, "", false, false)
        }

        if op.status == Cancelled {
          setProcState(prev => {
            let next = Object.assign(Object.make(), prev)
            next["active"] = false
            next
          })
          isVisible.current = false
        } else {
          setProcState(prev => {
            let newState = {
              "active": active,
              "progress": progress,
              "message": message,
              "phase": op.phase,
              "error": error,
              "onCancel": () => OperationLifecycle.cancel(op.id),
              "cancellable": op.cancellable,
              "eta": prev["eta"], // Preserve ETA from legacy events if any
            }
            newState
          })
          isVisible.current = active
        }
      } // Hide if currently visible
      else if isVisible.current {
        setProcState(prev => {
          let next = Object.assign(Object.make(), prev)
          next["active"] = false
          next
        })
        isVisible.current = false
      }

    | None =>
      // Only hide if we were visible
      if isVisible.current {
        setProcState(prev => {
          let next = Object.assign(Object.make(), prev)
          next["active"] = false
          next
        })
        isVisible.current = false
      }
    }

    Some(
      () => {
        visibilityTimer.current->Option.forEach(id => ReBindings.Window.clearTimeout(id))
      },
    )
  }, (activeOp, forceUpdate))

  React.useEffect0(() => {
    Logger.initialized(~module_="Sidebar")

    let unsubscribe = EventBus.subscribe(event => {
      switch event {
      | TriggerUpload =>
        switch Nullable.toOption(fileInputRef.current) {
        | Some(el) => ReBindings.Dom.click(el)
        | None => ()
        }
      | CancelActiveOperation =>
        // ESC key or any system-level cancel — invoke the active operation's abort
        Logger.info(~module_="Sidebar", ~message="CANCEL_ACTIVE_OPERATION_VIA_ESC", ())
        switch activeOpRef.current {
        | Some(op) => OperationLifecycle.cancel(op.id)
        | None => ()
        }
      | UpdateProcessing(payload) =>
        // Only update if no active OperationLifecycle op (to support legacy calls if any)
        // Or handle mixing? If OperationLifecycle is active, ignore legacy updates?
        // Since we migrated major flows, most should come via OperationLifecycle.
        // But UploadProcessor updates come via UpdateProcessing AND OperationLifecycle.
        // OperationLifecycle is preferred.

        switch activeOpRef.current {
        | Some(_) =>
          // Update ETA even if activeOp exists, as it's not in Lifecycle yet
          setProcState(
            prev => {
              let next = Object.assign(Object.make(), prev)
              next["eta"] = payload["eta"]
              next["message"] = payload["message"]
              next
            },
          )
        | None =>
          // Legacy fallback safety:
          // ignore late "active=true" payloads when there is no active lifecycle operation.
          // This prevents stale callbacks from resurrecting an endless progress UI.
          if payload["active"] {
            Logger.debug(
              ~module_="Sidebar",
              ~message="IGNORING_STALE_LEGACY_PROCESSING_UPDATE",
              ~data=Some({"message": payload["message"], "phase": payload["phase"]}),
              (),
            )
          } else {
            // Allow inactive payload to force clear.
            setProcState(
              _ =>
                {
                  "active": false,
                  "progress": payload["progress"],
                  "message": payload["message"],
                  "phase": payload["phase"],
                  "error": payload["error"],
                  "onCancel": payload["onCancel"],
                  "cancellable": false,
                  "eta": payload["eta"],
                },
            )
          }
        }
      | _ => ()
      }
    })
    Some(unsubscribe)
  })

  procState
}

let localAssetCount = (state: Types.state): int => {
  SidebarSaveSupport.localAssetCount(state)
}

let saveToServer = async (~state, ~dispatch, ~onPhase: option<string => unit>=?) => {
  await SidebarSaveSupport.saveToServer(~state, ~dispatch, ~onPhase?)
}

let handleSave = async (~mode, ~getState, ~signal, ~onCancel, ~dispatch) => {
  await SidebarSaveSupport.handleSave(~mode, ~getState, ~signal, ~onCancel, ~dispatch)
}
