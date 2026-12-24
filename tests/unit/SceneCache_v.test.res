/* tests/unit/SceneCache_v.test.res */
open Vitest
open Types

/* The source-url cache is keyed by scene id alone, and two projects can use the
   same scene ids. Without a clear on project change, the second project's
   scene-1 resolves to the first project's image - a wrong image, or a revoked
   object URL once that URL is revoked. */
test("a reused scene id resolves to the new project's image after a clear", t => {
  let first = SceneCache.getSourceUrl("scene-1", Url("blob:first-project"))
  t->expect(first)->Expect.toBe("blob:first-project")

  let cached = SceneCache.getSourceUrl("scene-1", Url("blob:second-project"))
  t->expect(cached)->Expect.toBe("blob:first-project")

  SceneCache.clearAll()

  let afterClear = SceneCache.getSourceUrl("scene-1", Url("blob:second-project"))
  t->expect(afterClear)->Expect.toBe("blob:second-project")
})

test("clearing does not disturb a scene that is loaded afterwards", t => {
  SceneCache.clearAll()
  let url = SceneCache.getSourceUrl("scene-2", Url("blob:fresh"))
  t->expect(url)->Expect.toBe("blob:fresh")
  let again = SceneCache.getSourceUrl("scene-2", Url("blob:other"))
  t->expect(again)->Expect.toBe("blob:fresh")
})
