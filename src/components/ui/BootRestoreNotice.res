/* The builder was asked for a saved tour and did not get one. Saving is off
   until it arrives, so this is where the user learns why the save went quiet,
   and the only way out of it that does not involve guessing. */

@scope(("window", "location")) @val external reload: unit => unit = "reload"

external makeStyle: {..} => ReactDOM.Style.t = "%identity"

@react.component
let make = (~reason: string, ~onStartNewTour: unit => unit) => {
  /* This notice sits in the content column, not across the whole window: the
     sidebar is a z-15000 panel, so a full-width bar was covered by it and the
     sentence started mid-word behind it. It is also above the chrome bar rather
     than over it - the chrome is pushed down by the notice's own height - so the
     message is readable in full, once, and the way out is beside it. */
  let cleanup: unit => unit = %raw(`(function () {
    function apply() {
      try {
        var el = document.querySelector('[data-testid="boot-restore-notice"]');
        if (!el) return;
        document.body.classList.add('boot-notice-open');
        document.body.style.setProperty('--boot-notice-height', el.offsetHeight + 'px');
      } catch (e) {}
    }
    apply();
    window.addEventListener('resize', apply);
    return function () {
      window.removeEventListener('resize', apply);
      document.body.classList.remove('boot-notice-open');
      document.body.style.removeProperty('--boot-notice-height');
    };
  })()`)
  React.useEffect0(() => {
    Some(() => cleanup())
  })

  <div
    className="fixed right-0 top-0 z-[16000] flex flex-wrap items-center justify-between gap-3 border-b border-amber-500/40 bg-amber-950/95 py-2 pl-4 pr-4 text-sm text-amber-100 shadow-lg"
    style={makeStyle({"left": "340px"})}
    role="alert"
    dataTestId="boot-restore-notice">
    <div className="flex flex-wrap items-center gap-2">
      <span className="font-semibold"> {React.string("Your tour did not open.")} </span>
      <span> {React.string(reason)} </span>
    </div>
    <div className="flex items-center gap-2">
      /* The escape route is the primary control. "Try again" retries the thing
         that just failed; starting a new tour is the action that always works, so
         it carries the filled treatment and comes first. It used to be an
         underlined link at 90% opacity - the quietest element in a notice whose
         whole purpose is to offer a way out. */
      <button
        type_="button"
        className="rounded bg-amber-400 px-3 py-1 font-semibold text-amber-950 hover:bg-amber-300"
        dataTestId="boot-restore-start-new"
        onClick={_ => onStartNewTour()}>
        {React.string("Start a new tour instead")}
      </button>
      <button
        type_="button"
        className="rounded border border-amber-400/60 px-3 py-1 font-medium text-amber-100 hover:bg-amber-900"
        onClick={_ => reload()}>
        {React.string("Try again")}
      </button>
    </div>
  </div>
}
