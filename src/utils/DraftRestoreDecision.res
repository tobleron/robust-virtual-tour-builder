/* src/utils/DraftRestoreDecision.res

   When a draft is left over from a previous session, the badge may only say
   that changes were not restored if a draft record exists for THIS project, it
   is newer than this device's last successful sync, and it holds work the
   server copy does not.

   The record carries the project id, the signature of the work and when it was
   written, in one place per project. It replaced three keys shared by every
   project on the origin (the project id, the signature and the sync time), which
   is how a draft belonging to project A put a notice on project B and then
   overwrote it. No record for this project means there is no draft to mention:
   the project opens silently. */

let shouldWarn = (
  ~record: option<DraftRecord.t>,
  ~lastSync: option<float>,
  ~sessionId: string,
  ~currentSignature: string,
): bool =>
  switch record {
  | Some(r) if r.projectId == sessionId =>
    let isNewer = switch lastSync {
    | Some(syncAt) => r.savedAt > syncAt
    | None => true
    }
    /* Without a signature on either side there is nothing to compare against, so
       the honest answer is "this is not provably different work" and the badge
       stays quiet. The current side matters as much as the record's: a caller
       that runs before the project it is describing has arrived cannot say what
       the server holds, and comparing against that emptiness announced lost work
       on every clean reopen. */
    r.signature != "" &&
    currentSignature != "" &&
    r.signature != currentSignature &&
    isNewer
  | _ => false
  }
