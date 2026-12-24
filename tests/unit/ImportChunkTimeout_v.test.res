/* tests/unit/ImportChunkTimeout_v.test.res */
open Vitest

@module("vitest") @scope("vi") external useFakeTimers: unit => unit = "useFakeTimers"
@module("vitest") @scope("vi") external useRealTimers: unit => unit = "useRealTimers"
@module("vitest") @scope("vi") external advanceTimersByTime: int => unit = "advanceTimersByTime"

/* A chunk request that never settles used to leave the import hanging with no
   message. The timeout turns that into an error the import can show. */
describe("import chunk timeout", () => {
  beforeEach(() => {
    let _ = useFakeTimers()
  })
  afterEach(() => {
    let _ = useRealTimers()
  })

  testAsync("a stalled request becomes an error instead of hanging", async t => {
    let stalled = Promise.make((_resolve, _reject) => ())
    let raced = ProjectImportOrchestrator.withTimeout(
      stalled,
      ~ms=1000,
      ~onTimeout="the server stopped answering",
    )
    let _ = advanceTimersByTime(1500)
    let result = await raced
    t->expect(result)->Expect.toEqual(Error("the server stopped answering"))
  })

  testAsync("a request that answers first keeps its own result", async t => {
    let fast = Promise.make((resolve, _reject) => resolve(Ok("chunk accepted")))
    let raced = ProjectImportOrchestrator.withTimeout(fast, ~ms=1000, ~onTimeout="timed out")
    let _ = advanceTimersByTime(1500)
    let result = await raced
    t->expect(result)->Expect.toEqual(Ok("chunk accepted"))
  })
})
