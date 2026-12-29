# Known red

Specs here fail for a defect this repo knows about. They are listed so nobody
reads them as a regression, and nobody deletes them as flaky. Each entry names
the defect, the evidence, and the condition that removes it.

## The load discards an edit made while it is still settling

- `save-survives-reload.spec.ts:17` and `save-badge-matches-gate.spec.ts:18` -
  **intermittent, same root cause.** Both rename the project right after a
  reload and assert a snapshot sync follows. On some runs the name field ends up
  holding the project's own name again, the edit never marks the project dirty,
  and nothing is sent; on others the same rename syncs. Four focused runs on
  2026-12-29 alternated between the two specs passing and failing with no app
  change between them (runs 52407538700, 52413208091, 52416150315, 52419054183).
- Evidence: `save-badge-matches-gate` prints `window.__VTB_SAVE_GATE__` and
  `window.__BOOTDBG__` on failure. In every failing run all four gate inputs are
  open (`autosaveMode`, `canSyncToServer`, `activeScenes`, `isProjectLoading`,
  `bootBlocked`) and `dirty` is false - the edit is discarded, not unsent. A
  real-keystroke helper with a retype did not change it, so this is the app, not
  a lost synthetic input event.
- Defect: the badge reads "All changes saved" before the load has finished
  populating the form, and the load's own passes keep landing after the scenes
  render, so a name typed in that window is replaced with nothing marked dirty.
  A person already typing when the page appears loses those keystrokes. Same
  silent-loss shape as the save-intent bugs, with the load as the trigger.
- Pinned reproduction: `load-window-keystrokes.spec.ts`, marked `test.fixme`.
- Removal condition: whoever fixes the badge/load item deletes this entry and
  un-fixmes `load-window-keystrokes.spec.ts` in the same commit. When that spec
  goes green, the fix works; the two rename specs above should then hold on
  every run.
