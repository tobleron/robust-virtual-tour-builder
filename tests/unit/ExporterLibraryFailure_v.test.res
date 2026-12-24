// @vitest-environment jsdom
// tests/unit/ExporterLibraryFailure_v.test.res
// A package without pannellum.js or pannellum.css opens blank, so a failed
// library fetch must stop the export instead of being logged and skipped.

open Vitest
open ReBindings

let mockFetch = (~ok: bool, ~status: int): unit =>
  %raw(`function(ok, status) {
    globalThis.fetch = vi.fn(() => Promise.resolve({
      ok: ok,
      status: status,
      blob: () => Promise.resolve(new Blob(["lib"], {type: "text/javascript"}))
    }));
  }`)(ok, status)

describe("export library packaging", () => {
  testAsync("the export stops when the viewer files cannot be downloaded", async t => {
    mockFetch(~ok=false, ~status=503)

    let result = await ExporterPackagingSceneAssets.appendLibraries(
      ~formData=FormData.newFormData(),
      ~signal=None,
    )

    switch result {
    | Ok() => t->expect("Ok")->Expect.toBe("Error")
    | Error(msg) =>
      t->expect(String.startsWith(msg, "ViewerFilesUnavailable"))->Expect.toBe(true)
      t
      ->expect(ApiErrorMessage.toUserMessage(msg))
      ->Expect.toBe(
        "The tour viewer files could not be downloaded. Check your connection and run the export again.",
      )
    }
  })

  testAsync("the viewer files are packaged when the download succeeds", async t => {
    mockFetch(~ok=true, ~status=200)

    let result = await ExporterPackagingSceneAssets.appendLibraries(
      ~formData=FormData.newFormData(),
      ~signal=None,
    )

    switch result {
    | Ok() => t->expect(true)->Expect.toBe(true)
    | Error(msg) => t->expect(msg)->Expect.toBe("Ok")
    }
  })
})
