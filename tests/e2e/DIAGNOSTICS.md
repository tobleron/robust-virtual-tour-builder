# Diagnostics: reading a failure instead of guessing at one

Two things came out of the save-and-load work on 2026-12-29 and they are worth
more than any single fix. Both are habits, not tools, but the tools are here so
the habits are cheap.

## Never let correctness depend on an event you did not observe

A save, a rename, a badge state - anything that has to be true - must be derived
from state the app owns, not from the assumption that an event arrived.

The case that cost a day: the project-name field is re-rendered as a load
settles. A keystroke whose `input` event lands on a node that is being replaced
never reaches React at all - the text is in the DOM, the field shows it, and the
component's handler is never called, so nothing is marked dirty, nothing is
scheduled, and the text sits on screen unsent. Typing the same thing a second
later works, which is why the failure looked like flakiness and why two specs
alternated between green and red with no code change between them.

The fix is not a longer wait or a retry. It is that the project follows the name
on screen, the field commits when the person leaves it, and the badge speaks for
the state the save gate reads. Correctness stopped depending on the event.

When a failure only happens sometimes, ask what event the code is trusting, and
make the answer something the app can observe for itself.

## A failure should name its cause, not invite a guess

Every state machine that has bitten us now records its inputs, bounded and cheap,
on `window`, and the specs print them when they fail:

- `window.__VTB_SAVE_GATE__` - the autosave gate on every run: `autosaveMode`,
  `canSyncToServer`, `activeScenes`, `isProjectLoading`, `bootBlocked`,
  `shouldSync`, `dirty`, `sessionId`. This is what distinguishes "the edit never
  arrived" from "the edit arrived and was not sent".
- `window.__VTB_NAME_FIELD__` - the name field: mounts, project replacements,
  adoptions from state, keystrokes, the debounce decision and each dispatch.
  This is what proved the input event was lost rather than the save being slow.
- `window.__BOOTDBG__` - the boot notes: sync time, draft time, record, project,
  and both content signatures. This is what showed a reopened project claiming
  its changes had not been restored.

Print them in the failure message, not only in the console - a run's console
output is not what anyone reads six weeks later.

`KNOWN_RED.md` in this directory is the other half: a red that is understood
goes there with its evidence, its reproduction and the condition that removes it,
so nobody reads it as a regression and nobody deletes it as flaky.
