/* @efficiency-role: infra-adapter */

type state =
  | Closed
  | Open
  | HalfOpen

type internalState =
  | ClosedState({failureCount: int})
  | OpenState({startTime: float})
  | HalfOpenState({successCount: int, failureCount: int, probing: bool})

type config = {
  failureThreshold: int,
  successThreshold: int,
  timeout: int,
  onStateTransition: option<(state, state) => unit>,
  onCircuitOpen: option<unit => unit>,
}

type t = {
  // JUSTIFIED: imperative singleton
  mutable internalState: internalState,
  /* When the current half-open probe was handed out. A probe that is claimed
     and never reported on used to hold the breaker in HalfOpen for ever: the
     flag is only cleared by recordSuccess or recordFailure, and a probe that
     times out records neither. */
  mutable probeStartedAt: option<float>,
  config: config,
}

/* How long a claimed probe may stay silent before the breaker takes the token
   back. Longer than any probe should take, shorter than the cooldown the person
   waits through, so a stuck probe costs one cooldown, not the session. */
let probeTimeoutMs = 10000

let make = (
  ~config={
    failureThreshold: 5,
    successThreshold: 2,
    timeout: 30000,
    onStateTransition: None,
    onCircuitOpen: None,
  },
) => {
  {
    internalState: ClosedState({failureCount: 0}),
    probeStartedAt: None,
    config,
  }
}

let internalStateToPublicState = s =>
  switch s {
  | ClosedState(_) => Closed
  | OpenState(_) => Open
  | HalfOpenState(_) => HalfOpen
  }

let getState = t => {
  internalStateToPublicState(t.internalState)
}

let stateToString = state =>
  switch state {
  | Closed => "Closed"
  | Open => "Open"
  | HalfOpen => "HalfOpen"
  }

/* Whether an open breaker's cooldown has run out, without moving the breaker or
   spending its probe. A retry loop needs to know "am I still locked out" without
   taking the single half-open probe that the attempt itself must spend. */
let cooldownElapsed = t =>
  switch t.internalState {
  | OpenState({startTime}) => Date.now() -. startTime >= Int.toFloat(t.config.timeout)
  | _ => true
  }

let canExecute = t => {
  switch t.internalState {
  | ClosedState(_) => true
  | OpenState({startTime}) =>
    if Date.now() -. startTime >= Int.toFloat(t.config.timeout) {
      let previous = getState(t)
      t.internalState = HalfOpenState({successCount: 0, failureCount: 0, probing: true})
      t.probeStartedAt = Some(Date.now())
      t.config.onStateTransition->Option.forEach(cb => cb(previous, HalfOpen))
      true
    } else {
      false
    }
  | HalfOpenState({probing, successCount, failureCount}) =>
    if probing {
      /* The belt: a probe that was handed out and never reported back gives the
         token up on its own, and the breaker starts a fresh cooldown instead of
         waiting for a report that is never coming. */
      let expired = switch t.probeStartedAt {
      | Some(startedAt) => Date.now() -. startedAt >= Int.toFloat(probeTimeoutMs)
      | None => true
      }
      if expired {
        let previous = getState(t)
        t.internalState = OpenState({startTime: Date.now()})
        t.probeStartedAt = None
        t.config.onStateTransition->Option.forEach(cb => cb(previous, Open))
        false
      } else {
        false
      }
    } else {
      t.internalState = HalfOpenState({successCount, failureCount, probing: true})
      t.probeStartedAt = Some(Date.now())
      true
    }
  }
}

let recordSuccess = t => {
  /* A report, whatever it says, means the probe is no longer outstanding. */
  t.probeStartedAt = None
  switch t.internalState {
  | HalfOpenState({successCount, failureCount}) =>
    let newSuccessCount = successCount + 1
    if newSuccessCount >= t.config.successThreshold {
      let previous = getState(t)
      t.internalState = ClosedState({failureCount: 0})
      t.config.onStateTransition->Option.forEach(cb => cb(previous, Closed))
    } else {
      t.internalState = HalfOpenState({
        successCount: newSuccessCount,
        failureCount,
        probing: false,
      })
    }
  | ClosedState(_) => t.internalState = ClosedState({failureCount: 0})
  | OpenState(_) => () // Should not happen usually, but ignore
  }
}

let recordFailure = t => {
  t.probeStartedAt = None
  let now = Date.now()
  switch t.internalState {
  | HalfOpenState({failureCount}) =>
    let newFailureCount = failureCount + 1
    if newFailureCount >= 2 {
      let previous = getState(t)
      t.internalState = OpenState({startTime: now})
      t.config.onStateTransition->Option.forEach(cb => cb(previous, Open))
      t.config.onCircuitOpen->Option.forEach(cb => cb())
    } else {
      t.internalState = HalfOpenState({
        successCount: 0,
        failureCount: newFailureCount,
        probing: false,
      })
    }
  | ClosedState({failureCount}) =>
    let newFailureCount = failureCount + 1
    if newFailureCount >= t.config.failureThreshold {
      let previous = getState(t)
      t.internalState = OpenState({startTime: now})
      t.config.onStateTransition->Option.forEach(cb => cb(previous, Open))
      t.config.onCircuitOpen->Option.forEach(cb => cb())
    } else {
      t.internalState = ClosedState({failureCount: newFailureCount})
    }
  | OpenState(_) =>
    // Reset timer on subsequent failures
    t.internalState = OpenState({startTime: now})
  }
}
