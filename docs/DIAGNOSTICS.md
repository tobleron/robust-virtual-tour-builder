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

## A fallback that answers 200 with the wrong thing is worse than a 404.

A 404 stops the layer that asked. A 200 carrying the wrong body travels: the
fetch succeeds, the next layer tries to use bytes it cannot use, and the error
that reaches a person names the wrong thing entirely. This cost an hour on the
export path. A scene restored from a saved project carried `originalFile:
Url("")`, the exporter preferred the original, fetched the empty string, and the
dev server answered that with `index.html` and a 200 - 4113 bytes of HTML. The
image decoder then failed and the app said "the source image could not be
decoded", which sends anyone reading it to image formats, formats, codecs and
fixtures, none of which were involved. The same shape appears wherever a
single-page app has a catch-all route: any path that is not a file is a
successful page. Three rules follow.

- Check what arrived, not just the status. `fetchSceneUrlBlob` now refuses a 200
  whose content type is not an image, and its message names the URL, the status,
  the type and the size.
- An empty value is not a value. Preferring `Some(f)` over `f` without asking
  whether `f` holds anything is how `Url("")` won over the real file. Skip it.
- When an error names something, check the name before believing it. "Could not
  be decoded" was true of the bytes and false about the cause.
