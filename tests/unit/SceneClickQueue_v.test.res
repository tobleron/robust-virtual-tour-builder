/* tests/unit/SceneClickQueue_v.test.res */
open Vitest

@module("vitest") @scope("vi") external useFakeTimers: unit => unit = "useFakeTimers"
@module("vitest") @scope("vi") external useRealTimers: unit => unit = "useRealTimers"
@module("vitest") @scope("vi") external advanceTimersByTime: int => unit = "advanceTimersByTime"

let currentTarget = () =>
  NavigationSupervisor.getCurrentTask()->Option.map(task => task.targetSceneId)

/* A scene click that arrives while navigation is busy must be queued and then
   applied, not dropped. A dropped click left the active scene unchanged, and
   the room-name menu - which acts on the active scene - then renamed a scene
   the user had not clicked. */
describe("queued scene click", () => {
  beforeEach(() => {
    let _ = useFakeTimers()
    NavigationSupervisor.reset()
  })

  afterEach(() => {
    NavigationSupervisor.reset()
    let _ = useRealTimers()
  })

  test("waits for the supervisor and then navigates to the clicked scene", t => {
    NavigationSupervisor.requestNavigation("scene-busy")
    t->expect(NavigationSupervisor.isIdle())->Expect.toBe(false)

    SceneListSupport.queueNavigationForScene(~sceneId="scene-clicked", ~attemptsLeft=5, ~delayMs=50, ())

    let _ = advanceTimersByTime(120)
    t->expect(NavigationSupervisor.isIdle())->Expect.toBe(false)
    t->expect(currentTarget())->Expect.toBe(Some("scene-busy"))

    // The in-flight navigation finishes; the queued click is applied on the next retry.
    NavigationSupervisor.reset()
    let _ = advanceTimersByTime(120)

    t->expect(currentTarget())->Expect.toBe(Some("scene-clicked"))
  })

  test("gives up instead of navigating when navigation never frees up", t => {
    NavigationSupervisor.requestNavigation("scene-busy")

    SceneListSupport.queueNavigationForScene(~sceneId="scene-clicked", ~attemptsLeft=2, ~delayMs=50, ())
    let _ = advanceTimersByTime(500)

    t->expect(currentTarget())->Expect.toBe(Some("scene-busy"))
  })
})
