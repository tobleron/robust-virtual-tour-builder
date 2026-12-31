/* The navigation budgets, as invariants rather than as numbers written down twice.

   Both of these were violated in the tree before 31 Dec 2026, and neither showed up
   as a failing unit test - they showed up as an e2e spec that failed about one run
   in three with the navigation FSM stuck in Stabilizing:
   - the client retry deadline was 60s against a 30s scene load timeout, so a retry
     could not land inside the window it existed for;
   - the swap readiness retries had only a count bound, 200 retries of 50ms*(n+1),
     which is 50 * (1+2+...+200) = 1,005,000 ms of Stabilizing before the fail-closed
     recovery - about seventeen minutes of frozen screen. */
open Vitest

describe("navigation budgets", () => {
  test("the client retry deadline lands inside the scene load timeout", t => {
    t->expect(AuthenticatedClient.retryTotalDeadlineMs < Constants.sceneLoadTimeout)->Expect.toBe(true)
  })

  test("a stuck swap fails closed in seconds, not minutes", t => {
    // Ten seconds is the chosen bound; fifteen is the ceiling this test allows, so
    // a future edit has room to move it but not to quietly return to minutes.
    t->expect(SceneTransition.swapRetryBudgetMs <= 15000)->Expect.toBe(true)
    t->expect(SceneTransition.swapRetryBudgetMs > 0)->Expect.toBe(true)
  })
})
