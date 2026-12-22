/* tests/unit/SidebarProjectLoadReadiness_v.test.res */
open Vitest
open Types

test("names the failed scene when the FSM error carries a target", t => {
  let got =
    SidebarProjectLoadReadiness.failureForNavigation(
      ~navigationFsm=ErrorFsm({code: "TIMEOUT", recoveryTarget: Some("scene-3")}),
      ~activeSceneId=Some("scene-0"),
    )
  t->expect(got)->Expect.toBe(Some("Scene scene-3 did not load (TIMEOUT)."))
})

test("falls back to the active scene when the error carries no target", t => {
  let got =
    SidebarProjectLoadReadiness.failureForNavigation(
      ~navigationFsm=ErrorFsm({code: "TIMEOUT", recoveryTarget: None}),
      ~activeSceneId=Some("scene-1"),
    )
  t->expect(got)->Expect.toBe(Some("Scene scene-1 did not load (TIMEOUT)."))
})

test("falls back to a readable label when there is no active scene either", t => {
  let got =
    SidebarProjectLoadReadiness.failureForNavigation(
      ~navigationFsm=ErrorFsm({code: "TIMEOUT", recoveryTarget: None}),
      ~activeSceneId=None,
    )
  t->expect(got)->Expect.toBe(Some("Scene the first scene did not load (TIMEOUT)."))
})

test("reports nothing while navigation is healthy", t => {
  let got =
    SidebarProjectLoadReadiness.failureForNavigation(
      ~navigationFsm=IdleFsm,
      ~activeSceneId=Some("scene-0"),
    )
  t->expect(got)->Expect.toBe(None)
})
