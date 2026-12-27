/* The visible half of SaveStatus: says whether the tour on screen is saved. */

@react.component
let make = () => {
  let (status, setStatus) = React.useState(() => SaveStatus.get())

  React.useEffect0(() => {
    let unsubscribe = SaveStatus.subscribe(next => setStatus(_ => next))
    Some(() => unsubscribe())
  })

  let tone = switch status {
  | SaveStatus.Saved => "text-emerald-600"
  | SaveStatus.Unsaved | SaveStatus.Saving => "text-amber-600"
  | SaveStatus.Failed(_) => "text-red-600"
  }

  <div className="flex items-center gap-2" dataTestId="save-status">
    <span className={"text-[11px] font-medium " ++ tone}>
      {React.string(SaveStatus.label(status))}
    </span>
  </div>
}
