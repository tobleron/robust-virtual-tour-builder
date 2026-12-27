/* tests/unit/FlushKeepalive_v.test.res */
/* The flush on hide asks for keepalive so the write outlives the page, but
   keepalive has a body limit. Above it the flush must still send: dropping the
   write would lose the biggest tours at the moment it matters most. */
open Vitest
open AppAutosave

@val external jsonParse: string => JSON.t = "JSON.parse"

let payloadOfSize = (bytes: int) =>
  jsonParse(`{"tourName":"` ++ String.repeat("x", bytes) ++ `"}`)

describe("flush keepalive", () => {
  test("a small payload asks for keepalive", t => {
    t->expect(flushKeepaliveFor(payloadOfSize(1000)))->Expect.toBe(true)
  })

  test("a payload near the limit still asks for it", t => {
    t->expect(flushKeepaliveFor(payloadOfSize(50000)))->Expect.toBe(true)
  })

  test("a payload past the limit is still sent, without keepalive", t => {
    /* Not "returns nothing" and not "skips the flush": false means an ordinary
       fetch, best effort, which is the most a browser allows for a body this
       size at close time. */
    t->expect(flushKeepaliveFor(payloadOfSize(70000)))->Expect.toBe(false)
  })
})
