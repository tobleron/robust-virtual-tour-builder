/* The visible half of SaveStatus: says whether the tour on screen is saved. */

@react.component
let make = (~onRetry: unit => unit) => {
  let (status, setStatus) = React.useState(() => SaveStatus.get())

  React.useEffect0(() => {
    let unsubscribe = SaveStatus.subscribe(next => setStatus(_ => next))
    Some(unsubscribe)
  })

  let tone = switch status {
  | SaveStatus.Saved => "text-emerald-600"
  | SaveStatus.Saving => "text-amber-600"
  | SaveStatus.Failed(_) | SaveStatus.Paused => "text-red-600"
  }

  <div className="flex items-center gap-2" dataTestId="save-status">
    <span className={"text-[11px] font-medium " ++ tone}>
      {React.string(SaveStatus.label(status))}
    </span>
    {if SaveStatus.isFailed(status) {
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
