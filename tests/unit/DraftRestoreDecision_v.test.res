// tests/unit/DraftRestoreDecision_v.test.res
// The badge may only say "last session's changes were not restored" when a
// draft record exists for THIS project and holds work the server copy does not.
//
// f74d1887 made it say so on every clean load, because opening a project writes
// a draft that is always newer than the last sync. bb964d72 then let a draft
// from one project speak for another: the verifier opened project B and was
// offered project A's work, and clicking restore wrote A over B. The record
// carries the project id next to the work, and a project with no record for it
// opens silently.

open Vitest

let record = (~projectId="proj-1", ~signature="Other tour|") =>
  Some({DraftRecord.projectId, signature, savedAt: 2000.0, baseVersion: "2026-12-28T12:00:00Z", tabId: "tab-1"})

let decide = (~record, ~lastSync=Some(1000.0), ~currentSignature="Tour|a:Scene 1") =>
  DraftRestoreDecision.shouldWarn(~record, ~lastSync, ~sessionId="proj-1", ~currentSignature)

describe("DraftRestoreDecision", () => {
  test("an identical draft is not a loss, so the badge says saved", t => {
    t
    ->expect(decide(~record=record(~signature="Tour|a:Scene 1")))
    ->Expect.toBe(false)
  })

  test("a draft record with different work is a loss and is announced", t => {
    t
    ->expect(decide(~record=record()))
    ->Expect.toBe(true)
  })

  test("no record for this project means nothing to announce", t => {
    t
    ->expect(decide(~record=None))
    ->Expect.toBe(false)
  })

  test("another project's record never speaks for this one", t => {
    t
    ->expect(decide(~record=record(~projectId="proj-2")))
    ->Expect.toBe(false)
  })

  test("an older record is not a loss even if it differs", t => {
    t
    ->expect(decide(~record=record(), ~lastSync=Some(3000.0)))
    ->Expect.toBe(false)
  })

  test("a record with no recorded signature is not provably different", t => {
    t
    ->expect(decide(~record=record(~signature="")))
    ->Expect.toBe(false)
  })

  /* The caller runs at boot, and boot decides asynchronously: before the project
     has been applied it cannot say what the server holds. That emptiness is not
     evidence of lost work, and comparing against it is how a clean reopen
     announced changes that were never lost. */
  test("an unknown current signature is not provably different either", t => {
    t
    ->expect(decide(~record=record(), ~currentSignature=""))
    ->Expect.toBe(false)
  })
})
