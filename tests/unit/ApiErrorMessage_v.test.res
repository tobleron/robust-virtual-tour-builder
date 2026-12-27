/* tests/unit/ApiErrorMessage_v.test.res */
/* Nothing a person reads may carry the machine string. These are the shapes
   failures actually arrive in: our own JSON, a proxy's HTML, a bare code, a
   rate limiter, a cancelled request. */
open Vitest
open ApiErrorMessage

describe("api error message", () => {
  test("the app's own error codes become sentences", t => {
    t->expect(toUserMessage("NetworkOffline"))->Expect.toEqual(
      "You are offline. Reconnect and try again.",
    )
    t->expect(toUserMessage("OperationCancelled"))->Expect.toEqual("The operation was cancelled.")
    t->expect(toUserMessage("RequestQueueOverflow"))->Expect.toEqual(
      "Too many requests are waiting. Try again in a moment.",
    )
    t->expect(toUserMessage("Circuit breaker is open"))->Expect.toEqual(
      "The server has been failing, so the app is waiting before it tries again.",
    )
    t->expect(toUserMessage("AbortError"))->Expect.toEqual("The operation was cancelled.")
    t->expect(toUserMessage("BulkheadRejected: save"))->Expect.toEqual(
      "The server is busy right now. Try again in a moment.",
    )
    t->expect(toUserMessage("RateLimited: 60"))->Expect.toEqual(
      "The server is limiting requests right now. Wait a moment and try again.",
    )
    t->expect(toUserMessage("TimeoutError: 10s"))->Expect.toEqual(
      "The request timed out before the server answered. Try again.",
    )
  })

  test("a status code becomes the sentence for that status", t => {
    t->expect(toUserMessage("HttpError: Status 401 - "))->Expect.toEqual(
      "You are not allowed to do that.",
    )
    t->expect(toUserMessage("HttpError: Status 404 - "))->Expect.toEqual(
      "The server could not find what the request asked for.",
    )
    t->expect(toUserMessage("HttpError: Status 408 - "))->Expect.toEqual(
      "The server took too long to answer.",
    )
    t->expect(toUserMessage("HttpError: Status 413 - "))->Expect.toEqual(
      "The file is too large for the server.",
    )
    t->expect(toUserMessage("HttpError: Status 415 - "))->Expect.toEqual(
      "The server does not accept that file type.",
    )
    t->expect(toUserMessage("HttpError: Status 500 - "))->Expect.toEqual(
      "The server hit an error and could not finish the request.",
    )
    t->expect(toUserMessage("HttpError: Status 418 - "))->Expect.toEqual("The request failed.")
  })

  test("a usable backend detail is shown, a payload is not", t => {
    t->expect(
      toUserMessage(`HttpError: Status 409 - {"error":"Conflict","details":"Someone else saved this tour."}`),
    )->Expect.toEqual("Someone else saved this tour.")
    let longDetail = String.repeat("x", 400)
    let longBody = `{"error":"` ++ longDetail ++ `"}`
    let fromLong = toUserMessage("HttpError: Status 400 - " ++ longBody)
    t->expect(fromLong)->Expect.toEqual("The server rejected the request.")
    t->expect(String.includes(fromLong, "xxxx"))->Expect.toBe(false)
    /* HTML from a proxy is not an explanation. */
    t->expect(toUserMessage("HttpError: Status 400 - <html>502 Bad Gateway</html>"))->Expect.toEqual(
      "The server rejected the request.",
    )
    /* JSON that carries no message field is a payload too. */
    t->expect(toUserMessage(`HttpError: Status 422 - {"code":"E_BAD"}`))->Expect.toEqual(
      "The server rejected the request.",
    )
  })

  test("an empty or unknown error still says something a person can act on", t => {
    t->expect(toUserMessage(""))->Expect.toEqual("Something went wrong. Try again.")
    t->expect(toUserMessage("   "))->Expect.toEqual("Something went wrong. Try again.")
  })
})
