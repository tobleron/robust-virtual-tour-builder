/* tests/unit/UrlUtils_v.test.res */
open Vitest
open UrlUtils

// Global mock for URL
let _ = %raw(`
  (function() {
    const mockURL = {
      createObjectURL: (obj) => {
        if (!obj) throw new Error("Invalid object");
        return "blob:mock-url";
      },
      revokeObjectURL: vi.fn()
    };
    globalThis.URL = mockURL;
    if (typeof window !== 'undefined') {
      window.URL = mockURL;
    }
  })()
`)

describe("UrlUtils - Object URL Management", () => {
  beforeEach(() => {
    let _ = %raw(`vi.clearAllMocks()`)
  })

  test("fileToUrl returns raw string for Url variant", t => {
    let url = "https://example.com/pano.jpg"
    let f = Types.Url(url)
    t->expect(fileToUrl(f))->Expect.toBe(url)
  })

  test("fileToUrl returns object URL for Blob variant", t => {
    let b = Obj.magic({"size": 100})
    let f = Types.Blob(b)
    t->expect(fileToUrl(f))->Expect.toBe("blob:mock-url")
  })

  test("fileToUrl returns object URL for File variant", t => {
    let fileObj = Obj.magic({"name": "test.jpg"})
    let f = Types.File(fileObj)
    t->expect(fileToUrl(f))->Expect.toBe("blob:mock-url")
  })

  test("safeCreateObjectURL returns empty string and logs error on failure", t => {
    // Force error by passing null to our mock which throws
    let result = safeCreateObjectURL(Obj.magic(Nullable.null))
    t->expect(result)->Expect.toBe("")
  })

  test("revokeUrl calls revokeObjectURL for blob URLs after delay", t => {
    let _ = %raw(`vi.useFakeTimers()`)
    revokeUrl("blob:mock-url")
    // Should not be called immediately
    let callsBefore = %raw(`URL.revokeObjectURL.mock.calls.length`)
    t->expect(callsBefore)->Expect.toBe(0)

    // Fast-forward 5 seconds
    let _ = %raw(`vi.advanceTimersByTime(5000)`)

    let callsAfter = %raw(`URL.revokeObjectURL.mock.calls.length`)
    t->expect(callsAfter)->Expect.toBe(1)
    let _ = %raw(`vi.useRealTimers()`)
  })

  test("revokeUrl skips revokeObjectURL for http URLs", t => {
    revokeUrl("http://example.com")
    let calls = %raw(`URL.revokeObjectURL.mock.calls.length`)
    t->expect(calls)->Expect.toBe(0)
  })

  /* These are the functions the export uses to turn a room name into the file
     name inside the package, and to read a name back out of a URL. The package
     that 404'd every scene came from exactly this rule going uncovered. */
  test("stripExtension drops only the last extension", t => {
    t->expect(stripExtension("Scene 1.webp"))->Expect.toBe("Scene 1")
    t->expect(stripExtension("noext"))->Expect.toBe("noext")
    t->expect(stripExtension("a.b.webp"))->Expect.toBe("a.b")
    t->expect(stripExtension(""))->Expect.toBe("")
  })

  test("getExtension reports the last extension and falls back to webp", t => {
    t->expect(getExtension("Scene 1.webp"))->Expect.toBe("webp")
    t->expect(getExtension("a.b.png"))->Expect.toBe("png")
    t->expect(getExtension("noext"))->Expect.toBe("webp")
  })

  test("stripQuery and stripQueryAndFragment keep the path", t => {
    t->expect(stripQuery("x.webp?a=1"))->Expect.toBe("x.webp")
    t->expect(stripQuery("x.webp"))->Expect.toBe("x.webp")
    t->expect(stripQueryAndFragment("x.webp?a=1#frag"))->Expect.toBe("x.webp")
  })

  test("decodeURIComponentSafely returns malformed input unchanged", t => {
    t->expect(decodeURIComponentSafely("Scene%201.webp"))->Expect.toBe("Scene 1.webp")
    t->expect(decodeURIComponentSafely("%E0%A4%A"))->Expect.toBe("%E0%A4%A")
  })

  test("getFileNameFromUrl takes the last segment and decodes it", t => {
    t->expect(getFileNameFromUrl("https://h/a/Scene%201.webp?x=1"))->Expect.toBe("Scene 1.webp")
    t->expect(getFileNameFromUrl("https://h/a/"))->Expect.toBe("")
  })
})