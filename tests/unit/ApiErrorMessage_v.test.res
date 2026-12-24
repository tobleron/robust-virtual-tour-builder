// tests/unit/ApiErrorMessage_v.test.res
// The strings that reach a person when a request fails. Before this, the toast
// showed the response body verbatim: a JSON envelope, an HTML error page or the
// bytes of a request that died mid-upload.

open Vitest

describe("ApiErrorMessage", () => {
  test("a rate limit is explained, not echoed", t => {
    t
    ->expect(
      ApiErrorMessage.toUserMessage("HttpError: Status 429 - {\"error\":\"Too Many Requests\"}"),
    )
    ->Expect.toBe("The server is limiting requests right now. Wait a moment and try again.")
  })

  test("an HTML error page never reaches the user", t => {
    let msg = ApiErrorMessage.toUserMessage(
      "HttpError: Status 502 - <html><body><h1>Bad Gateway</h1></body></html>",
    )
    t->expect(String.includes(msg, "<"))->Expect.toBe(false)
    t->expect(String.includes(msg, "Status"))->Expect.toBe(false)
    t->expect(msg)->Expect.toBe("The server hit an error and could not finish the request.")
  })

  test("a binary body never reaches the user", t => {
    let msg = ApiErrorMessage.toUserMessage("HttpError: Status 500 - PK\u0003\u0004\u0000\u0000binary")
    t->expect(String.includes(msg, "PK"))->Expect.toBe(false)
    t->expect(msg)->Expect.toBe("The server hit an error and could not finish the request.")
  })

  test("a backend detail is used when it is a sentence", t => {
    let body = `{"error":"Bad Request","details":"The panorama is too small to import."}`
    t
    ->expect(ApiErrorMessage.toUserMessage("HttpError: Status 400 - " ++ body))
    ->Expect.toBe("The panorama is too small to import.")
  })

  test("a backend detail that is markup is not used", t => {
    let body = `{"error":"Bad Request","details":"<div class=\\"x\\">oops</div>"}`
    t
    ->expect(ApiErrorMessage.toUserMessage("HttpError: Status 422 - " ++ body))
    ->Expect.toBe("The server rejected the request.")
  })

  test("a missing file is named as such", t => {
    t
    ->expect(ApiErrorMessage.toUserMessage("HttpError: Status 404 - {}"))
    ->Expect.toBe("The server could not find what the request asked for.")
  })

  test("an oversized upload is explained", t => {
    t
    ->expect(ApiErrorMessage.toUserMessage("HttpError: Status 413 - {}"))
    ->Expect.toBe("The file is too large for the server.")
  })

  test("a rate limit reported as a retry delay is explained", t => {
    t
    ->expect(ApiErrorMessage.toUserMessage("RateLimited: 60"))
    ->Expect.toBe("The server is limiting requests right now. Wait a moment and try again.")
  })

  test("a full request queue is explained", t => {
    t
    ->expect(ApiErrorMessage.toUserMessage("RequestQueueOverflow"))
    ->Expect.toBe("Too many requests are waiting. Try again in a moment.")
  })

  test("a timeout is explained", t => {
    t
    ->expect(ApiErrorMessage.toUserMessage("TimeoutError: Request timed out after 60000ms"))
    ->Expect.toBe("The request timed out before the server answered. Try again.")
  })

  test("an app sentence is passed through unchanged", t => {
    t
    ->expect(ApiErrorMessage.toUserMessage("Export blocked: tag every scene first."))
    ->Expect.toBe("Export blocked: tag every scene first.")
  })

  test("an empty message still says something", t => {
    t->expect(ApiErrorMessage.toUserMessage(""))->Expect.toBe("Something went wrong. Try again.")
  })
})
