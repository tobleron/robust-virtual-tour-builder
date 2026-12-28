/* src/utils/DraftRestoreDecision.res

   When a draft is left over from a previous session, the badge may only say
   that changes were not restored if a draft record exists for THIS project and
   holds work the server copy does not.

   It used to compare a timestamp and a signature against one slot shared by
   every project on the origin, which is how a draft belonging to project A put
   a notice on project B and then overwrote it. The record carries the project
   id next to the work, so the comparison cannot be made without it. No record
   for this project means there is no draft to mention: the project opens
   silently. */

let shouldWarn = (
  ~record: option<DraftRecord.t>,
  ~sessionId: string,
  ~currentSignature: string,
): bool =>
  switch record {
  | Some(r) if r.projectId == sessionId && r.signature != "" && r.signature != currentSignature =>
    true
  | _ => false
  }
