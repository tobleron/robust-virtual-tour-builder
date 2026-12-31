/* Whether the work in front of the person is actually saved.
   A save that fails has to say so, and a save that has not finished yet must
   not look like one that did: the app used to show nothing at all for the
   twenty-four seconds a failing save spent retrying, which is how someone
   closes a tab believing their tour is stored. */

/* `Loading` exists because the badge used to say "All changes saved" over a
   project that was still arriving: the form was not populated yet, so anything
   typed into it was replaced when the load landed, and the person had no sign
   that their keystrokes were going nowhere. The badge speaks for the same state
   the save gate reads (the app is opening a project) instead of for the intent
   flag alone. */
type status = Saved | Saving | Loading | Blocked | Failed(string) | Paused | Conflict

let current = ref(Saved)
let listeners = ref([])

let get = () => current.contents

let set = (status: status) => {
  current := status
  listeners.contents->Belt.Array.forEach(listener => listener(status))
}

let subscribe = (listener: status => unit) => {
  listeners := Belt.Array.concat(listeners.contents, [listener])
  () =>
    listeners := listeners.contents->Belt.Array.keep(existing => existing !== listener)
}

let label = (status: status) =>
  switch status {
  | Saved => "All changes saved"
  | Loading => "Opening your tour..."
  /* Saving is off because the tour that was expected did not open. Saying "All
     changes saved" here is the worst of the lies: nothing on screen is saved,
     and nothing will be until the person starts a new tour or the old one
     arrives. The notice above the sidebar carries the way out. */
  | Blocked => "Saving is off - your last tour did not open"
  | Saving => "Unsaved changes"
  | Failed(_) => "Not saved - retrying"
  /* The server is not reachable at all: saying "retrying" over a loop that the
     circuit breaker is short-circuiting would be a promise the app cannot keep. */
  | Paused => "Not saved - server not responding"
  /* A refused save is not a lost one: the edit is still on screen and still in
     the draft. Saying only "not saved" would leave the person wondering whether
     their work survived. */
  | Conflict => "Not saved - this tour was changed somewhere else. Your edit was not written over it."
  }

let isFailed = (status: status) =>
  switch status {
  | Failed(_) | Paused | Conflict => true
  | Saved | Saving | Loading | Blocked => false
  }

let isConflict = (status: status) =>
  switch status {
  | Conflict => true
  | _ => false
  }

/* A project that was opened with a newer local draft the app could not apply.
   The work is still on the device and is not in the project on screen, so the
   badge must not say the project is saved: that is the sentence that turns a
   lost edit into a lost edit nobody noticed. */
let draftNotRestored = ref(false)
let draftListeners = ref([])

let getDraftNotRestored = () => draftNotRestored.contents

let setDraftNotRestored = (value: bool) => {
  if draftNotRestored.contents != value {
    draftNotRestored := value
    draftListeners.contents->Belt.Array.forEach(listener => listener(value))
  }
}

let subscribeDraftNotRestored = (listener: bool => unit) => {
  draftListeners := Belt.Array.concat(draftListeners.contents, [listener])
  () =>
    draftListeners := draftListeners.contents->Belt.Array.keep(existing => existing !== listener)
}

/* Whether the boot-time draft decision has run at all. The badge says "All
   changes saved" both before that decision and when the decision finds nothing
   to warn about, so a test cannot tell the two apart from the text - and a test
   that guesses how long a decision takes is a clock, not a check. This is the
   signal: set once, after the decision, whatever it decided. */
let draftDecisionDone = ref(false)
let draftDecisionListeners = ref([])

let getDraftDecisionDone = () => draftDecisionDone.contents

let markDraftDecisionDone = () => {
  if !draftDecisionDone.contents {
    draftDecisionDone := true
    draftDecisionListeners.contents->Belt.Array.forEach(listener => listener(true))
  }
}

let subscribeDraftDecisionDone = (listener: bool => unit) => {
  draftDecisionListeners := Belt.Array.concat(draftDecisionListeners.contents, [listener])
  () =>
    draftDecisionListeners :=
      draftDecisionListeners.contents->Belt.Array.keep(existing => existing !== listener)
}

let draftNotRestoredLabel = "Not saved - last session's changes were not restored"

/* The work was put back from this device and is on its way to the server. The
   line goes when a save lands, because then it is saved like anything else. */
let restoredWork = ref(false)
let getRestoredWork = () => restoredWork.contents
let setRestoredWork = (value: bool) => restoredWork := value
let restoredWorkLabel = "Your unsaved work was restored from this device"

/* A retry the person asked for. The autosave hook listens for it and runs a
   sync on the next tick instead of waiting out its cadence. */
let retryListeners = ref([])

let subscribeRetry = (listener: unit => unit) => {
  retryListeners := Belt.Array.concat(retryListeners.contents, [listener])
  () =>
    retryListeners := retryListeners.contents->Belt.Array.keep(existing => existing !== listener)
}

let requestRetry = () => retryListeners.contents->Belt.Array.forEach(listener => listener())
