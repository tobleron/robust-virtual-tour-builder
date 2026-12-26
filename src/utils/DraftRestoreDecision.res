/* src/utils/DraftRestoreDecision.res

   When a local draft is left over from a previous session, the badge may only
   say that changes were not restored if the draft really holds work the server
   copy does not. Merely being newer proves nothing: opening a project writes a
   draft, so every clean load has a draft that is newer than the last sync. */

let shouldWarn = (
  ~lastSync: option<float>,
  ~draftTimestamp: float,
  ~draftProjectId: option<string>,
  ~sessionId: string,
  ~draftSignature: option<string>,
  ~currentSignature: string,
): bool =>
  switch draftProjectId {
  | Some(id) if id == sessionId =>
    let isNewer = switch lastSync {
    | Some(syncAt) => draftTimestamp > syncAt
    | None => true
    }
    /* Without a recorded signature there is nothing to compare against, so the
       honest answer is "this is not provably different work" and the badge
       stays quiet. */
    let differs = switch draftSignature {
    | Some(stored) => stored != currentSignature
    | None => false
    }
    isNewer && differs
  | _ => false
  }
