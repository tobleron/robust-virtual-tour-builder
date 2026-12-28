/* src/utils/PendingDraftRestore.res

   The other half of "last session's changes were not restored". The badge can say
   the work is on this device; without a way to put it back, that sentence only
   tells someone their afternoon is somewhere they cannot reach.

   The draft is applied the same way a saved tour is opened: it is staged here and
   the builder reloads, so boot hands it to the builder through the one
   normalization path that works (index.js). Dispatching the raw payload at the
   builder was tried before and replaced a live tour with an empty one - a second
   decoder is the bug, not the fix. */

let slotKey = "vtb_pending_draft_restore"
let staleKey = "vtb_draft_stale"

let stringify: 'a => string = %raw(`JSON.stringify`)

let stage = (~sessionId: string, ~projectData: JSON.t) => {
  try {
    Dom.Storage2.localStorage->Dom.Storage2.setItem(
      slotKey,
      stringify({"sessionId": sessionId, "projectData": projectData}),
    )
    Dom.Storage2.localStorage->Dom.Storage2.removeItem(staleKey)
  } catch {
  | _ => ()
  }
}

/* A staged draft that lands on a different session, or on a boot that fails, must
   not hijack the next open. index.js consumes the slot before it looks at
   anything else, so this is only the belt to that braces. */
let clearSlot = () => {
  try {
    Dom.Storage2.localStorage->Dom.Storage2.removeItem(slotKey)
    Dom.Storage2.localStorage->Dom.Storage2.removeItem(staleKey)
  } catch {
  | _ => ()
  }
}

let isStale = (): bool => {
  try {
    switch Dom.Storage2.localStorage->Dom.Storage2.getItem(staleKey) {
    | Some(_) => true
    | None => false
    }
  } catch {
  | _ => false
  }
}

/* Discard means the draft is gone: the slices, the remembered draft project and
   its signature, and the notice itself. A draft left behind would warn again on
   the next open, which is how a person learns to ignore the warning. */
let discard = () => {
  PersistenceLayer.clearSession()
  clearSlot()
  LastServerSync.clearDraft()
  SaveStatus.setDraftNotRestored(false)
}
