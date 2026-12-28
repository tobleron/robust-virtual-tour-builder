/* Whether the work in front of the person is actually saved.

   The branch that ships has no answer to that question at all: a save that
   failed, one still in flight and one that landed all looked the same, because
   nothing was on screen. This is the trimmed version of main's module - no
   conflict conversation and no paused breaker state, because this branch has
   neither - with the same wording, so the two branches say the same sentence
   to the person. */

type status = Saved | Unsaved | Saving | Failed(string)

let current = ref(Saved)
let listeners = ref([])

let get = () => current.contents

let set = (status: status) => {
  current := status
  listeners.contents->Belt.Array.forEach(listener => listener(status))
}

let subscribe = (listener: status => unit) => {
  listeners := Belt.Array.concat(listeners.contents, [listener])
  () => listeners := listeners.contents->Belt.Array.keep(existing => existing !== listener)
}

let label = (status: status) =>
  switch status {
  | Saved => "All changes saved"
  /* An edit that has not reached the server yet, and the moment it is on its
     way. "Saving" and "unsaved" are the same promise to the person: it is not
     stored yet. */
  | Unsaved | Saving => "Unsaved changes"
  /* No HTTP, no status code, no timestamp: what a person needs is whether the
     work is stored, not what the server said. */
  | Failed(_) => "Not saved"
  }

let isFailed = (status: status) =>
  switch status {
  | Failed(_) => true
  | Saved | Unsaved | Saving => false
  }

/* A retry the person asked for, or one an event asked for. The autosave hook
   listens for it and runs a sync on the next tick instead of waiting out its
   cadence - without it a save that failed during an outage never recovers, even
   once the connection is back. */
let retryListeners = ref([])

let subscribeRetry = (listener: unit => unit) => {
  retryListeners := Belt.Array.concat(retryListeners.contents, [listener])
  () =>
    retryListeners := retryListeners.contents->Belt.Array.keep(existing => existing !== listener)
}

let requestRetry = () => retryListeners.contents->Belt.Array.forEach(listener => listener())
