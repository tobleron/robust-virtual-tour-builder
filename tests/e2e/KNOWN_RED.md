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

## Cluster attribution

A spec's name is not its cause. These are listed so the next triage does not
count them in the wrong cluster.

- `hotspot-overlap-a01.spec.ts` is not a hotspot failure. The `waitForFunction`
  that times out at line 45 waits for `sceneOrder.length >= 3` after loading
  `layan_complete_tour.zip`; the project never loaded, so the overlap probe at
  line 75 never runs. It belongs to the project-load cluster. Misclassified by
  name, found Dec 29 while splitting the hotspot cluster.
