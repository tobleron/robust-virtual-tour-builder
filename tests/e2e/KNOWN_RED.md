# Known red

Specs here fail for a defect this repo knows about. They are listed so nobody
reads them as a regression, and nobody deletes them as flaky. Each entry names
the defect, the evidence, and the condition that removes it.

No entries. The load-window entry was removed when the fix landed: the name field
no longer takes typing for a project that has not arrived, and the badge says the
tour is opening instead of claiming it is saved. `load-window-keystrokes.spec.ts`
is un-fixmed and holds that, and `save-survives-reload.spec.ts` and
`save-badge-matches-gate.spec.ts` stopped alternating once the field was no longer
editable during the load.
