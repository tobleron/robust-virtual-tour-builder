// tests/unit/ProjectManagerUrlFallback_v.test.res
// A draft written before its image was uploaded carries a blob: reference, and a
// blob is dead in the next session. The loader is supposed to recover by looking
// the image up in the project's asset store - but it derives the lookup key from
// the scene's display name, which is the field a person changes most. This pins
// what the loader actually does so the recovery path is not "it worked once".

open Vitest

let scene = (~name: string, ~file: string): Types.scene => {
  id: "s1",
  name,
  file: Url(file),
  tinyFile: None,
  originalFile: None,
  hotspots: [],
  category: "",
  floor: "",
  label: "",
  quality: None,
  colorGroup: None,
  _metadataSource: "",
  categorySet: false,
  labelSet: false,
  isAutoForward: false,
  sequenceId: 1,
}

let urlOf = (s: Types.scene) =>
  switch ProjectManagerUrl.rebuildSceneUrls([s], ~sessionId="proj-1")->Belt.Array.get(0) {
  | Some(rebuilt) =>
    switch rebuilt.file {
    | Url(u) => u
    | _ => ""
    }
  | None => ""
  }

describe("ProjectManagerUrl rebuild for a dead blob", () => {
  test("a dead blob falls back to the project asset store", t => {
    let url = urlOf(scene(~name="Room 1", ~file="blob:http://localhost/dead"))
    t->expect(url->String.includes("/api/project/proj-1/file/"))->Expect.toBe(true)
  })

  /* This pins today's behaviour, and today's behaviour is the defect: assets
     are uploaded under the scene's name at upload time
     (ProjectApiSnapshots.syncSnapshotAssets uses scene.name as the multipart
     filename), so a room renamed after its upload asks for an asset under a name
     that was never stored. When the lookup keys on something immutable, this
     assertion flips - it is here so that change is deliberate. */
  test("the fallback key is the display name, so a renamed room asks for an asset under its new name", t => {
    let url = urlOf(scene(~name="Kitchen", ~file="blob:http://localhost/dead"))
    t->expect(url->String.includes("Kitchen"))->Expect.toBe(true)
  })
})
