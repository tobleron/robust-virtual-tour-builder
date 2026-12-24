/* src/utils/ApiErrorMessage.res */
/* Failures reach the app as machine strings: `HttpError: Status 500 - <body>`,
   `RateLimited: 60`, `RequestQueueOverflow`, `TimeoutError: ...`. The body can be
   JSON from our own backend, HTML from a proxy, or binary from a request that
   died mid-upload, and none of that belongs in front of a person.

   The machine string stays the error value, because retry classification and
   logging read it. Only what the user sees goes through here, and what comes
   out is one sentence that says what happened and what to do next. */

let detailFieldDecoder = JsonCombinators.Json.Decode.oneOf([
  JsonCombinators.Json.Decode.field("details", JsonCombinators.Json.Decode.string),
  JsonCombinators.Json.Decode.field("detail", JsonCombinators.Json.Decode.string),
  JsonCombinators.Json.Decode.field("message", JsonCombinators.Json.Decode.string),
  JsonCombinators.Json.Decode.field("error", JsonCombinators.Json.Decode.string),
])

/* A backend detail is only usable when it is a short sentence. Anything long,
   markup or blank is a payload, not an explanation. */
let usableDetail = (detail: string): option<string> => {
  let trimmed = String.trim(detail)
  if trimmed == "" || String.length(trimmed) > 300 {
    None
  } else if String.startsWith(trimmed, "<") || String.startsWith(trimmed, "{") {
    None
  } else {
    Some(trimmed)
  }
}

let detailFromBody = (body: string): option<string> =>
  switch JsonCombinators.Json.parse(body) {
  | Ok(json) =>
    switch JsonCombinators.Json.decode(json, detailFieldDecoder) {
    | Ok(detail) => usableDetail(detail)
    | Error(_) => None
    }
  | Error(_) => None
  }

let statusSentence = (status: int): string =>
  switch status {
  | 400 | 422 => "The server rejected the request."
  | 401 | 403 => "You are not allowed to do that."
  | 404 => "The server could not find what the request asked for."
  | 408 | 504 => "The server took too long to answer."
  | 409 => "This project changed on the server. Reload it and try again."
  | 413 => "The file is too large for the server."
  | 415 => "The server does not accept that file type."
  | 429 => "The server is limiting requests right now. Wait a moment and try again."
  | status if status >= 500 => "The server hit an error and could not finish the request."
  | _ => "The request failed."
  }

/* `HttpError: Status 400 - <body>` keeps the body after the first separator. */
let bodyAfterStatus = (error: string): string => {
  let parts = String.split(error, " - ")
  if Array.length(parts) < 2 {
    ""
  } else {
    Belt.Array.slice(parts, ~offset=1, ~len=Array.length(parts) - 1)->Belt.Array.joinWith(" - ", s => s)
  }
}

let sentenceForStatus = (~status: int, ~body: string): string =>
  switch status {
  | 400 | 409 | 422 =>
    switch detailFromBody(body) {
    | Some(detail) => detail
    | None => statusSentence(status)
    }
  | _ => statusSentence(status)
  }

let toUserMessage = (error: string): string => {
  let trimmed = String.trim(error)
  switch trimmed {
  | "NetworkOffline" => "You are offline. Reconnect and try again."
  | "OperationCancelled" => "The operation was cancelled."
  | "RequestQueueOverflow" => "Too many requests are waiting. Try again in a moment."
  | "Circuit breaker is open" =>
    "The server has been failing, so the app is waiting before it tries again."
  | "AbortError" => "The operation was cancelled."
  | _ =>
    if String.startsWith(trimmed, "BulkheadRejected") {
      "The server is busy right now. Try again in a moment."
    } else if String.startsWith(trimmed, "RateLimited: ") {
      statusSentence(429)
    } else if String.startsWith(trimmed, "ViewerFilesUnavailable") {
      "The tour viewer files could not be downloaded. Check your connection and run the export again."
    } else if String.startsWith(trimmed, "TimeoutError") {
      "The request timed out before the server answered. Try again."
    } else {
      switch RetryClassification.parseHttpStatusCode(trimmed) {
      | Some(status) => sentenceForStatus(~status, ~body=bodyAfterStatus(trimmed))
      | None => if trimmed == "" {
          "Something went wrong. Try again."
        } else {
          trimmed
        }
      }
    }
  }
}
