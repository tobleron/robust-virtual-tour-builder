# Diagnostics: how to tell a proof from a plausible story

Rules earned by getting them wrong in this repository. Each one has the run that
taught it.

## A log line existing is not a proof. The value it carries has to match an independent measurement.

A probe asserted that a `SESSION_VIEW_STORED` entry appeared after a drag, and
that a reload restored *something*. Both were true on a commit where drags
stored nothing: the entry was the load-time write, and its yaw was the same
constant on every run. The probe was asserting about the instrument, not about
the behaviour.

What a session-view proof has to do instead: read the camera at the moment of
release from the viewer, read the yaw the log line carries, and compare them
within a tolerance. Then switch away and back and compare the restored camera
against the same number. Three values, two comparisons - not one existence check.

The same shape as "a counter is itself a probe": if the assertion cannot be
wrong in the way the bug is wrong, it is not testing the bug.

## A function that is defined and never called is worse than a missing one.

`attachDocumentMouseUp` existed in `ViewerAdapter.res`, was documented in a
comment explaining exactly why the document needs a capture-phase mouseup
listener, and was never called. The handler that was supposed to record a drag's
release was dead code. It compiled, it read as wired, and the comment above it
described behaviour the build did not have.

When a behaviour depends on a listener, the check is not "does the handler
exist" but "is it attached": grep for the call site, or assert the effect in the
browser. Prefer attaching inside the function that registers its siblings, so a
future reader cannot add one and forget the other.

## A guard whose condition cannot be true needs a test that satisfies it.

Guards added to block a bad state are only half-tested by a case that hits the
block. Add the case where the guard's condition is met, or the guard silently
becomes a permanent refusal. `assetsResolve` was written as a guard and behaved
as a veto: any single scene whose image did not answer discarded the whole
draft, including the ordinary case of a room whose photo had not uploaded yet.

## Measure the camera, not the click.

Probes that click the stage to read the camera change the camera, open hotspot
menus and navigate. Read state that the interaction does not touch (a viewer
handle, a mirror written on release) or the measurement contaminates the thing
it measures.
