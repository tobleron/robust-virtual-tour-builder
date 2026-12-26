// tests/unit/DraftRestoreDecision_v.test.res
// The badge may only say "last session's changes were not restored" when a
// draft genuinely holds work the server copy does not. f74d1887 made it say so
// on every clean load, because opening a project writes a draft that is always
// newer than the last sync.

open Vitest

let decide = (~lastSync, ~draftTimestamp, ~draftSignature) =>
  DraftRestoreDecision.shouldWarn(
    ~lastSync,
    ~draftTimestamp,
    ~draftProjectId=Some("proj-1"),
    ~sessionId="proj-1",
    ~draftSignature,
    ~currentSignature="Tour|a:Scene 1",
  )

describe("DraftRestoreDecision", () => {
  test("an identical draft is not a loss, so the badge says saved", t => {
    t
    ->expect(decide(~lastSync=Some(1000.0), ~draftTimestamp=2000.0, ~draftSignature=Some("Tour|a:Scene 1")))
    ->Expect.toBe(false)
  })

  test("an older draft is not a loss even if it differs", t => {
    t
    ->expect(decide(~lastSync=Some(3000.0), ~draftTimestamp=2000.0, ~draftSignature=Some("Other tour|")))
    ->Expect.toBe(false)
  })

  test("a newer draft with different work is a loss and is announced", t => {
    t
    ->expect(decide(~lastSync=Some(1000.0), ~draftTimestamp=2000.0, ~draftSignature=Some("Other tour|")))
    ->Expect.toBe(true)
  })

  test("another project's draft never speaks for this one", t => {
    t
    ->expect(
      DraftRestoreDecision.shouldWarn(
        ~lastSync=Some(1000.0),
        ~draftTimestamp=2000.0,
        ~draftProjectId=Some("proj-2"),
        ~sessionId="proj-1",
        ~draftSignature=Some("Other tour|"),
        ~currentSignature="Tour|a:Scene 1",
      ),
    )
    ->Expect.toBe(false)
  })

  test("a draft with no recorded signature is not provably different", t => {
    t
    ->expect(decide(~lastSync=Some(1000.0), ~draftTimestamp=2000.0, ~draftSignature=None))
    ->Expect.toBe(false)
  })
})
