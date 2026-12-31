/* The visible half of SaveStatus: says whether the tour on screen is saved. */

@react.component
let make = (~onRetry: unit => unit, ~onLoadTheirs: unit => unit) => {
  let (status, setStatus) = React.useState(() => SaveStatus.get())
  let (draftNotice, setDraftNotice) = React.useState(() => SaveStatus.getDraftNotRestored())
  let (draftDecisionDone, setDraftDecisionDone) = React.useState(() =>
    SaveStatus.getDraftDecisionDone()
  )
  let rootRef = React.useRef(Nullable.null)

  /* Publish "the draft decision has run" to the DOM. The text alone cannot say
     it: the badge reads "All changes saved" both before the decision and after
     a decision that found nothing to warn about. */
  React.useEffect1(() => {
    switch Nullable.toOption(rootRef.current) {
    | Some(element) =>
      DomBindings.Dom.setAttribute(element, "data-draft-checked", draftDecisionDone ? "true" : "false")
    | None => ()
    }
    None
  }, [draftDecisionDone])

  React.useEffect0(() => {
    let unsubscribe = SaveStatus.subscribe(next => setStatus(_ => next))
    let unsubscribeDraft = SaveStatus.subscribeDraftNotRestored(value => setDraftNotice(_ => value))
    let unsubscribeDecision = SaveStatus.subscribeDraftDecisionDone(value =>
      setDraftDecisionDone(_ => value)
    )
    Some(() => {
      unsubscribe()
      unsubscribeDraft()
      unsubscribeDecision()
    })
  })

  let tone = switch status {
  | SaveStatus.Saved => "text-emerald-600"
  | SaveStatus.Saving | SaveStatus.Loading => "text-amber-600"
  | SaveStatus.Blocked => "text-red-600"
  | SaveStatus.Failed(_) | SaveStatus.Paused | SaveStatus.Conflict => "text-red-600"
  }

  /* Announced to screen readers: save state is the one status the editor
     keeps changing, and the builder had no live region at all once a project
     was open (the only one existed in the empty shell). */
  <div
    className="flex items-center gap-2"
    dataTestId="save-status"
    role="status"
    ariaLive=#polite
    ref={ReactDOM.Ref.domRef(rootRef)}>
    {if draftNotice {
      /* The project on screen is not the last thing the person worked on, and
         the difference is only on this device. Say so instead of claiming the
         project is saved. */
      <span className="text-[11px] font-medium text-amber-600">
        {React.string(SaveStatus.draftNotRestoredLabel)}
      </span>
    } else {
      <span className={"text-[11px] font-medium " ++ tone}>
        {React.string(
          if SaveStatus.getRestoredWork() {
            SaveStatus.restoredWorkLabel
          } else {
            SaveStatus.label(status)
          },
        )}
      </span>
    }}
    {if SaveStatus.isConflict(status) {
      <div className="flex items-center gap-2">
        <button
          type_="button"
          className="text-[11px] underline text-red-700 hover:text-red-800"
          dataTestId="save-status-load-theirs"
          onClick={_ => onLoadTheirs()}>
          {React.string("Load theirs (discards mine)")}
        </button>
        <button
          type_="button"
          className="text-[11px] underline text-red-700 hover:text-red-800"
          dataTestId="save-status-keep-mine"
          onClick={_ => onRetry()}>
          {React.string("Keep mine (replaces theirs)")}
        </button>
      </div>
    } else if SaveStatus.isFailed(status) {
      <button
        type_="button"
        className="text-[11px] underline text-red-700 hover:text-red-800"
        dataTestId="save-status-retry"
        onClick={_ => onRetry()}>
        {React.string("Retry")}
      </button>
    } else {
      React.null
    }}
  </div>
}
