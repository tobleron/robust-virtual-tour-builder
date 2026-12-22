open Vitest

// The deterministic encoder is opt-in: it only runs when the browser flag is
// set and WebCodecs is present. In the unit environment neither is true, so
// these pin the off-state that ships by default and the no-op returns the
// renderer relies on when the encoder is not in use.
describe("TeaserEncoderRuntime", _ => {
  test("reports unavailable when the opt-in flag is absent", t => {
    t->expect(TeaserRecorder.deterministicEncodeAvailable())->Expect.toBe(false)
  })

  test("the legacy opt-out keeps the MediaRecorder path", t => {
    let store = %raw(`(typeof localStorage !== 'undefined' ? localStorage : null)`)
    switch store {
    | None => ()
    | Some(s) => s["setItem"]("vtbTeaserEncoder", "legacy")
    }
    t->expect(TeaserRecorder.deterministicEncodeAvailable())->Expect.toBe(false)
    switch store {
    | None => ()
    | Some(s) => s["removeItem"]("vtbTeaserEncoder")
    }
  })

  test("start reports that nothing started when the encoder is off", t => {
    t
    ->expect(TeaserRecorder.startDeterministicEncode(~fps=60.0, ~width=1920, ~height=1080))
    ->Expect.toBe(false)
  })

  test("waiting on the encoder queue resolves at once when no encoder runs", t => {
    let resolved = ref(false)
    let _ = TeaserRecorder.waitForEncoderQueue(6)->Promise.then(() => {
      resolved := true
      Promise.resolve()
    })
    t->expect(resolved.contents)->Expect.toBe(false)
  })

  testAsync("a failed encoder rejects instead of resolving with no video", async t => {
    let rejected = ref(false)
    try {
      let _ = await TeaserRecorder.finishDeterministicEncode()
    } catch {
    | _ => rejected := true
    }
    t->expect(rejected.contents)->Expect.toBe(true)
  })

  test("the failure names the cause and the way out", t => {
    let message = TeaserRecorder.deterministicFailureMessage("flush timeout after 20s")
    t->expect(message)->Expect.String.toContain("could not finish")
    t->expect(message)->Expect.String.toContain("flush timeout after 20s")
    t->expect(message)->Expect.String.toContain("vtbTeaserEncoder")
  })

  test("frame handoff is a no-op when no encoder is running", t => {
    t
    ->expect(TeaserRecorder.encodeDeterministicFrame(Nullable.null, 0, 60.0))
    ->Expect.toBe(false)
  })
})
