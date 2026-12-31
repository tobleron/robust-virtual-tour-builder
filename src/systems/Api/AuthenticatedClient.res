/* The retry deadline for authenticated API calls. It must stay under
   Constants.sceneLoadTimeout (30s): a retry budget longer than the load timeout
   cannot land a retry inside the window it exists for - the load has already
   given up by the time the retry deadline expires - and every attempt re-downloads
   a large panorama on the connection that was already struggling. The navigation
   budget test pins the relationship so changing either number is a deliberate act. */
let retryTotalDeadlineMs = 20000

open ReBindings
include AuthenticatedClientRequest

let requestWithRetry = (
  url,
  ~method=?,
  ~body=?,
  ~formData=?,
  ~headers=Dict.make(),
  ~signal: option<ReBindings.AbortSignal.t>=?,
  ~retryConfig: option<Retry.config>=?,
  ~operationId: option<string>=?,
  ~dedupeKey: option<string>=?,
  ~keepalive=false,
  (),
) => {
  // Inject Request ID for distributed tracing and retry linking
  let requestId = try {
    Crypto.randomUUID()
  } catch {
  | _ => "req_" ++ Float.toString(Date.now())
  }
  let incidentNotificationId = "api-incident-" ++ requestId
  let resolvedSignal = switch signal {
  | Some(s) => s
  | None => ReBindings.AbortController.signal(ReBindings.AbortController.make())
  }
  let defaultRetryConfig: Retry.config = {
    maxRetries: 3,
    initialDelayMs: 500,
    maxDelayMs: 8000,
    backoffMultiplier: 2.0,
    jitter: true,
    totalDeadlineMs: retryTotalDeadlineMs,
  }
  let domain = CircuitBreakerRegistry.resolveDomainForUrl(url)
  let domainBreaker = getDomainCircuitBreaker(domain)
  let sawConnectivityRetry = ref(false)

  let runRequest = () =>
    Retry.execute(
      ~fn=(~signal) =>
        request(
          url,
          ~method=method->Option.getOr("GET"),
          ~body?,
          ~formData?,
          ~headers,
          ~signal,
          ~requestId,
          ~operationId?,
          ~bypassOfflineGate=true,
          ~keepalive,
          (),
        ),
      ~signal=resolvedSignal,
      ~config=Option.getOr(retryConfig, defaultRetryConfig),
      /* "Am I still locked out?" - not "what was stored last time?". getState
         only reports stored state, and the cooldown that lets a request through
         again lives in the state machine, so reading it alone left the retry
         loop short-circuiting for ever and the tour unsaved with no request.
         This asks the stored state and the clock, and moves nothing: the probe
         belongs to the attempt. */
      ~isCircuitOpen=() =>
        CircuitBreaker.getState(domainBreaker) === CircuitBreaker.Open &&
        !CircuitBreaker.cooldownElapsed(domainBreaker),
      ~budgetKey="api:" ++ url,
      ~shouldRetry=error => {
        if (
          error == "NetworkOffline" ||
          error == "OperationCancelled" ||
          error == "Circuit breaker is open"
        ) {
          false
        } else if String.startsWith(error, "RateLimited: ") {
          true
        } else {
          Retry.defaultShouldRetry(error)
        }
      },
      ~onRetry=(attempt, error, delay) => {
        Logger.warn(
          ~module_="AuthenticatedClient",
          ~message="RETRY_ATTEMPT",
          ~data=Some({
            "attempt": attempt,
            "error": error,
            "delay": delay,
          }),
          (),
        )

        let isConnectivityIncident = RetryClassification.isConnectivityIncidentError(error)
        if isConnectivityIncident {
          sawConnectivityRetry := true
        } else {
          NotificationManager.dispatch({
            id: incidentNotificationId,
            importance: Warning,
            context: Operation("api"),
            message: "Connection issue detected. Retrying request.",
            details: Some(
              `Attempt ${Belt.Int.toString(
                  attempt,
                )} failed (${error}). Next attempt in ${Float.toString(
                  Float.fromInt(delay) /. 1000.0,
                )}s`,
            ),
            action: None,
            duration: 10000,
            dismissible: true,
            createdAt: Date.now(),
          })
        }
      },
      ~getDelay=(error, _) => {
        if String.startsWith(error, "RateLimited: ") {
          let parts = String.split(error, ": ")
          if Array.length(parts) == 2 {
            parts[1]->Option.flatMap(Belt.Int.fromString)->Option.map(s => s * 1000)
          } else {
            None
          }
        } else {
          None
        }
      },
    )->Promise.then(result => {
      switch result {
      | Retry.Success(_, attempts) if attempts > 1 && !sawConnectivityRetry.contents =>
        NotificationManager.dispatch({
          id: incidentNotificationId,
          importance: Success,
          context: Operation("api"),
          message: "Connection recovered.",
          details: Some("Request succeeded after retries."),
          action: None,
          duration: 4000,
          dismissible: true,
          createdAt: Date.now(),
        })
      | Retry.Success(_, _) if sawConnectivityRetry.contents =>
        NotificationManager.dismiss(incidentNotificationId)
      | Retry.Exhausted("AbortError") => NotificationManager.dismiss(incidentNotificationId)
      | Retry.Exhausted(error) if RetryClassification.isConnectivityIncidentError(error) =>
        NotificationManager.dismiss(incidentNotificationId)
      | Retry.Exhausted(error)
        if RetryClassification.parseHttpStatusCode(error) == Some(409) =>
        /* A refused write is not a failed request. The save path owns that
           conversation: the badge says the change is not saved and the person
           chooses which version wins. A generic "Request failed" toast here
           put raw HTTP in front of them on top of the honest message. */
        NotificationManager.dismiss(incidentNotificationId)
      | Retry.Exhausted(error) =>
        NotificationManager.dispatch({
          id: incidentNotificationId,
          importance: Error,
          context: Operation("api"),
          message: "Request failed.",
          /* One sentence, never the body: the machine string carries JSON, a
             status code and a timestamp that belong in the log. */
          details: Some(ApiErrorMessage.toUserMessage(error)),
          action: None,
          duration: NotificationTypes.defaultTimeoutMs(Error),
          dismissible: true,
          createdAt: Date.now(),
        })
      | _ => ()
      }
      Promise.resolve(result)
    })

  switch dedupeKey {
  | Some(key) =>
    RequestDeduplicator.run(~key, ~task=() => {
      Logger.debug(
        ~module_="AuthenticatedClient",
        ~message="REQUEST_DEDUP_ACTIVE",
        ~data=Some({"key": key, "url": url}),
        (),
      )
      runRequest()
    })
  | None => runRequest()
  }
}
