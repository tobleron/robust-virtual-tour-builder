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

The other half of the same mistake is a test that is green because the guard
fired. `duplicate-room-names-block-export.spec.ts` loaded a package with two
rooms called Kitchen and required the export to refuse. Importing normalises a
room's name to `<sequence>_<label>.webp`, so those two rooms became
`1_Scene 1.webp` and `2_Scene 2.webp` and the export was allowed - and the spec
went red. It then passed again on the next head, for the wrong reason: that run
happened to export before the names were normalised, so the guard refused a
legitimate tour and the spec called that a pass. A refusal is the bad state for
a tour that should export.

Two lessons, both about reach. First, the fixture stopped reaching the guard
when the code that produces a room's name changed, and nothing tied the two
together. Second, when a guard's condition becomes unreachable through the
product's own flow, the test belongs at the check, not at a browser that has to
construct a state the product cannot produce: the refusal is now four unit tests
on `Exporter.duplicateImageNames`, and the browser spec asserts the ordinary
case, that a two-room tour uploads. A browser test for an unreachable guard is
either red for nothing or green for the wrong reason, and this one managed both
within a day.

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

## OPEN DEFECT: after a retried scene load, the machine sits in Stabilizing and nothing completes it.

Found 2026-12-31 by `tests/e2e/race-certification.spec.ts:98` ("Rapid Scene
Interaction Stress Loop (CPU 6x)"), and still open. Read this before changing the
navigation FSM; two attempts to fix it were made and both were reverted, and the
second one tells you where the wall is.

**The symptom.** A hundred rapid scene clicks under `Emulation.setCPUThrottlingRate`
6x, then a 75s wait for the machine to settle. The spec asserts the settled state
is `{inFlight: false, isBusy: false, fsmTag: 'IdleFsm'}`. It settles somewhere
else, and which somewhere else depends on the code, which is the point.

**Measurement 1, before any change:** three runs, 2 failed, 1 passed. Both
failures read `fsmTag: ErrorFsm`.

**Why ErrorFsm is a dead end** (`src/systems/Navigation/NavigationFSM.res`): the
rule at line 101 takes `(Preloading(t), LoadTimeout)` to
`ErrorFsm({code: "TIMEOUT", recoveryTarget: Some(t.targetSceneId)})`. The only
transition out is `(ErrorFsm(e), RecoveryTriggered(...))` at line 103 - and
nothing in the application ever dispatched `RecoveryTriggered`. Searching the
whole source, that event appears only in its type definition
(`src/core/Types.res:262`) and in that one rule. Every other action falls through
`(s, _) => s`, so after one timed-out load a person's next click changed nothing.

**Attempt 1 (reverted):** dispatch `LoadTimeout` then `RecoveryTriggered` from
`NavigationControllerRuntime.handleLoadTimeout` on the first timeout for a room,
and `Reset` on the second. Measured: still `ErrorFsm`. Two dispatches in one tick
did not both land.

**Attempt 2 (reverted):** add a rule taking `(Preloading(_), RecoveryTriggered)`
straight to `Preloading(attempt: 2)` so the retry never passes through ErrorFsm,
and dispatch `RecoveryTriggered` alone. Measured over three runs: 2 passed, 1
failed - and the failure was `fsmTag: Stabilizing`. The same stall appeared on
2026-12-30 at 02:30, from a different change that sent a click in ErrorFsm
straight to `Preloading`. So the retry itself is not what breaks; what follows it
does.

**The question.** After a retry, the machine reaches `Stabilizing` and never
receives `TransitionComplete` or `StabilizeComplete`, so it never reaches
`IdleFsm`. `TransitionComplete` is dispatched by the blink loop in
`src/systems/Navigation/NavigationRenderer.res` (see the `switch currentFsm`
around line 128, where `Transitioning`/`Stabilizing` dispatch it and `ErrorFsm`
cancels with `NavCancelled`). If the loop is not finishing for a load that was
retried, the thing to find out is what the renderer is waiting on for that load -
a texture that never arrives after the aborted attempt, a waypoint request that
was dropped when the first task was aborted, or a loop that was cancelled and
never restarted. Nothing in the FSM will answer it; the answer is in what the
aborted load leaves behind.

**How to start.** Reproduce locally: the spec runs in ~2.1 minutes on a machine
with a dev server and backend up (see `docs/VIEWER-LIFECYCLE.md` for the
pipeline). Instrument `NavigationRenderer`'s blink loop for the scene being
retried - whether it is running at all, and what it is waiting for - rather than
adding another FSM rule. Do not change `Constants.sceneLoadTimeout` (30s) or the
retry deadline (60s, `src/systems/Api/AuthenticatedClient.res:29`) to make it
pass: that pair is a product decision under review, and they change together with
a measurement.

**Read a green run as a coin flip, not a fix.** It passes roughly one run in
three without any change at all (measured 03:34 that night, no FSM code touched
between the failing runs and it).

## A helper that performs an action and returns without proving the action happened

`renameProject` typed the new name, waited for the badge to leave "All changes
saved", made a second attempt, and returned. It threw nothing when neither
attempt landed, so a rename that never reached the reducer looked exactly like a
successful step. The spec that used it then waited thirty seconds for a sync
request that could never be sent, and failed on a count - pointing at the save
path, which was innocent.

The evidence that it never landed came from the app's own intent log: the whole
log was one entry, the load's clear, with no `SetTourName` in it at all, and the
field and the state both still carried the project's own name.

Two earlier defects have the same shape, which is why this is a shape and not an
anecdote:
- a duplicate-name spec that asserted the export button was visible, which it
  was whether or not the duplicate guard worked;
- a save spec that counted sync requests, which counted requests but never
  checked that any of them carried the change.

The rule: a helper ends by asserting the effect it exists to cause, in the place
a person would look for it - the field's value, the state's value, the element
the dialog opened - and throws with what it saw when the effect is missing. A
step whose failure is indistinguishable from its success does not just fail to
catch a bug; it moves the failure somewhere that names the wrong cause, which
costs more than having no step at all.

## Four shapes of work that is not work

Four defects found on one day, all the same mistake wearing different clothes:
something that looks like work and is not. They are worth recognising together,
because each one cost time to find and each one was invisible from the outside.

**A step that cannot fail.** A test helper that places a hotspot asserted
nothing, so 15 call sites across 5 spec files inherited a precondition nobody
checked: the helper could do nothing at all and the specs still ran. Worse, on a
machine with no WebGL the panorama never renders, so the helper *could not*
succeed there - and a red on that machine proved nothing about the product.
Before you believe a failure, check that the rig could have produced a pass.

**A condition that cannot be true.** A guard that compares a value against
something it can never equal, or an assertion that passes when the feature is
dead - "the field refused typing" also passes when the field never opens. Pair
every negative assertion with its positive half, or it is a comment, not a test.

**A value nothing reads.** `CanonicalTraversal.derive` built
`admissibleOrdersByLinkId` on every derivation: for each link, every position,
each candidate order validated by a full walk - N times N whole-order
validations, per derive. Its only consumer in the codebase was a unit test. On a
29-scene tour that was about 2,500 validations per derivation, 108,618 during a
single import, all thrown away. Removing the eager computation took the import
to 99 calls, one per dispatch. When a hot path looks expensive, check first
whether its output has a reader.

**A log line the harness wrote on purpose.** A shard log showed
`IMPORT_ABORT_START ... HttpError: Status 500 - {"message":"chunk failed"}` and
the obvious reading was a real upload failure that broke the test after it. It
was `chunked-import.spec.ts` returning that 500 from a route mock as the thing
it was testing. Before calling a log line a product failure, grep the test tree
for the literal string: two lines that read identically can be a mock and a real
fault, and only one of them is a bug.

**An assertion loose enough to be satisfied by the wrong element.**
`accessibility-comprehensive` created a hotspot with a helper that placed
nothing and then waited for `page.locator('[role="dialog"]').first()`. It passed
for as long as an Alt+click on the viewer centre opened *some* dialog - the
popover of a hotspot that fixture already had - and went red when that stopped.
A bare role selector, or `.first()` on one, cannot tell the dialog it meant from
the dialog that happened to be there. When a test fails on a locator like that,
ask what else could satisfy it before assuming the feature broke.

Stated positively, and this is the rule the six shapes add up to: **an assertion
should name the thing it means, not the shape of the thing it means.** Name the
dialog by its own content (`[role="dialog"]:has(#link-target)`), not by being a
dialog. Six shapes is enough; the lesson is one sentence.

**A rig that could not have produced a pass.** A measurement taken immediately
after a build, on a cold dev bundle, showed 5.4 seconds of long tasks in a
two-second window and was reported as a standing idle loop; four later windows
on a warm bundle showed none. The environment, not the product, produced the
finding. Say which machine, which build and which state a number came from, and
re-measure before you build a story on it.

**A teaser crash at the 900-frame mark is a memory question first.** The
verifier's first teaser attempt on aad63e59 crashed the page at t+20.9s, just
after the 900-frame ledger entry, on a box running four other backends with
about 570 MB free of 1.98 GB. The same probe, unchanged, with 1.09 GB free,
produced 18,957,381 bytes at 19.4s and the 60/300/900 then done ledger. Nothing
in the encoder changed between the two attempts. So when a CI teaser dies late
and the log ends around 900 frames, check what else the runner was doing and how
much memory it had before reading the encode: the encode finishes at a byte
count, and a page that dies without one has usually been starved, not broken.

## Candidate, not a shape: a readiness probe that reads its answer cross-origin

This is recorded as a candidate with its evidence rather than as a seventh shape,
because the evidence points both ways and nobody has seen the response headers.

`waitForBackendReady` required two answers at once: a direct request to
`http://127.0.0.1:8080/health`, and a `fetch` from the page to that same absolute
URL. The second one is cross-origin - the page is served from `localhost:3000` -
and it runs *before any navigation*: `waitForBuilderShellReady` calls
`waitForBackendReady` first, so the page is still `about:blank` and its fetch
carries `Origin: null`.

Evidence for the explanation: one failing run logged 600 `GET /health` requests
from a Chrome user agent while the loop never became satisfied, which is what
"the request arrives and the page cannot read the answer" looks like from the
server's side.

Evidence against: forty spec files load a project through the same helper and
pass on the same runs, so the probe usually succeeds. The likely reason is a
permissive `Access-Control-Allow-Origin: *` from the dev backend, which a
null-origin request accepts - but that header was never logged, so which branch
was taken is unknown.

Moot as of this commit: the in-page probe asks `/health` on the page's own
origin, which the dev server proxies to the backend, so no CORS decision is
involved. If it fails again the message prints both probes' status and the first
120 characters of their bodies.

The general rule this is an instance of: a gate that cannot report why it failed
is not a gate. "Backend did not become healthy" cost two runs and named no
cause; a probe that prints what it saw costs one line.
