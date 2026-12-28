/* The visible half of SaveStatus: says whether the tour on screen is saved. */

@react.component
let make = (~onRetry: unit => unit, ~onLoadTheirs: unit => unit, ~onRestoreDraft: unit => unit, ~onDiscardDraft: unit => unit) => {
  let (status, setStatus) = React.useState(() => SaveStatus.get())
  let (draftNotice, setDraftNotice) = React.useState(() => SaveStatus.getDraftNotRestored())

  React.useEffect0(() => {
    let unsubscribe = SaveStatus.subscribe(next => setStatus(_ => next))
    let unsubscribeDraft = SaveStatus.subscribeDraftNotRestored(value => setDraftNotice(_ => value))
    Some(() => {
      unsubscribe()
      unsubscribeDraft()
    })
  })

  let tone = switch status {
  | SaveStatus.Saved => "text-emerald-600"
  | SaveStatus.Saving => "text-amber-600"
  | SaveStatus.Failed(_) | SaveStatus.Paused | SaveStatus.Conflict => "text-red-600"
  }

  <div className="flex items-center gap-2" dataTestId="save-status">
    {if draftNotice {
      /* The project on screen is not the last thing the person worked on, and
         the difference is only on this device. Say so instead of claiming the
         project is saved. */
      /* Being told is not being able to recover: the work is on this device, so
         offer the two honest outcomes and nothing else. */
      <>
        <span className="text-[11px] font-medium text-amber-600">
          {React.string(SaveStatus.draftNotRestoredLabel)}
        </span>
        <button
        type_="button"
        className="text-[11px] underline text-amber-700 hover:text-amber-900"
        dataTestId="save-status-restore-draft"
          onClick={_ => onRestoreDraft()}>
          {React.string("Restore my changes from this device")}
        </button>
        <button
          type_="button"
          className="text-[11px] underline text-amber-700 hover:text-amber-900"
          dataTestId="save-status-discard-draft"
          onClick={_ => onDiscardDraft()}>
          {React.string("Discard them")}
        </button>
      </>
    } else {
      <span className={"text-[11px] font-medium " ++ tone}>
        {React.string(SaveStatus.label(status))}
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
