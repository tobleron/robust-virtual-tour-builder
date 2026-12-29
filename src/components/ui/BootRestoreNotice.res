/* The builder was asked for a saved tour and did not get one. Saving is off
   until it arrives, so this is where the user learns why the save went quiet,
   and the only way out of it that does not involve guessing. */

@scope(("window", "location")) @val external reload: unit => unit = "reload"

@react.component
let make = (~reason: string, ~onStartNewTour: unit => unit) => {
  <div
    /* Above the builder's own chrome bar (z-index 70): that bar is fixed across
       the top and its account chip sat over this notice's buttons, so the way
       out of the blocked state could be seen and not pressed. */
    className="fixed inset-x-0 top-0 z-[80] flex flex-wrap items-center justify-between gap-3 border-b border-amber-500/40 bg-amber-950/95 px-4 py-2 text-sm text-amber-100 shadow-lg"
    role="alert"
    dataTestId="boot-restore-notice">
    <div className="flex flex-wrap items-center gap-2">
      <span className="font-semibold"> {React.string("Your tour did not open.")} </span>
      <span> {React.string(reason)} </span>
      <span className="text-amber-200/80">
        {React.string("Saving is off until it loads, so nothing can overwrite it.")}
      </span>
    </div>
    <div className="flex items-center gap-2">
      <button
        type_="button"
        className="rounded border border-amber-400/60 px-3 py-1 font-medium text-amber-100 hover:bg-amber-900"
        onClick={_ => reload()}>
        {React.string("Try again")}
      </button>
      <button
        type_="button"
        className="rounded px-3 py-1 text-amber-200/90 underline hover:text-amber-100"
        dataTestId="boot-restore-start-new"
        onClick={_ => onStartNewTour()}>
        {React.string("Start a new tour instead")}
      </button>
    </div>
  </div>
}
