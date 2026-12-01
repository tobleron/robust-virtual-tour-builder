// @efficiency: infra-adapter
open Vitest

describe("ImageValidator", () => {
  let mockFile = (name, type_) => {
    Obj.magic({"name": name, "type": type_})
  }

  test("validateFiles filters non-images", t => {
    let f1 = mockFile("test.jpg", "image/jpeg")
    let f2 = mockFile("test.txt", "text/plain")
    let invalid = ref([])
    let result = ImageValidator.validateFiles(
      [f1, f2],
      name => {
        let _ = Array.push(invalid.contents, name)
      },
    )

    t->expect(Array.length(result))->Expect.toBe(1)
    t->expect(Array.length(invalid.contents))->Expect.toBe(1)
    t->expect(Belt.Array.getExn(invalid.contents, 0))->Expect.toBe("test.txt")
  })

  test("validateFiles handles case insensitive extensions", t => {
    let f1 = mockFile("test.JPG", "image/jpeg")
    let result = ImageValidator.validateFiles([f1], _ => ())
    t->expect(Array.length(result))->Expect.toBe(1)
  })

  test("validateFiles rejects unsupported image mime types", t => {
    let f1 = mockFile("test.heic", "image/heic")
    let invalid = ref([])
    let result = ImageValidator.validateFiles(
      [f1],
      name => {
        let _ = Array.push(invalid.contents, name)
      },
    )

    t->expect(Array.length(result))->Expect.toBe(0)
    t->expect(Array.length(invalid.contents))->Expect.toBe(1)
    t->expect(Belt.Array.getExn(invalid.contents, 0))->Expect.toBe("test.heic")
  })

  test("validateFiles accepts extension fallback when mime is empty", t => {
    let f1 = mockFile("test.webp", "")
    let result = ImageValidator.validateFiles([f1], _ => ())
    t->expect(Array.length(result))->Expect.toBe(1)
  })

  test("isEquirectangularRatio accepts 2:1 panoramas", t => {
    t->expect(ImageValidator.isEquirectangularRatio(~width=5760, ~height=2880))->Expect.toBe(true)
    t->expect(ImageValidator.isEquirectangularRatio(~width=6080, ~height=3040))->Expect.toBe(true)
  })

  test("isEquirectangularRatio rejects non-panoramas and bad sizes", t => {
    t->expect(ImageValidator.isEquirectangularRatio(~width=4000, ~height=3000))->Expect.toBe(false)
    t->expect(ImageValidator.isEquirectangularRatio(~width=1080, ~height=1920))->Expect.toBe(false)
    t->expect(ImageValidator.isEquirectangularRatio(~width=0, ~height=100))->Expect.toBe(false)
    t->expect(ImageValidator.isEquirectangularRatio(~width=100, ~height=0))->Expect.toBe(false)
  })

  test("equirectangularWarning is silent for 2:1 panoramas", t => {
    t
    ->expect(ImageValidator.equirectangularWarning(~name="pano.jpg", ~width=5760, ~height=2880))
    ->Expect.toBe("")
  })

  test("equirectangularWarning explains a non-2:1 file", t => {
    let message = ImageValidator.equirectangularWarning(
      ~name="photo.jpg",
      ~width=4000,
      ~height=3000,
    )
    t->expect(message)->Expect.String.toContain("photo.jpg")
    t->expect(message)->Expect.String.toContain("4000x3000")
    t->expect(message)->Expect.String.toContain("1.33:1")
    t->expect(message)->Expect.String.toContain("2:1")
  })
})
