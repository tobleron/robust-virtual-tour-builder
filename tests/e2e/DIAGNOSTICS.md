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

## Patterns to look for

Two shapes the audit found that no single test owns. Neither is a bug waiting
for a fixer; both are things to check when you are already in the code.

### A resource claimed before an await, released only on the success path

Section 8 of the audit found three: a breaker state that never expired, a
bulkhead slot held by a fetch that hung, a half-open probe that was never
reported. The shape is always the same - acquire, `await`, release in the
success branch, and an error path that returns before the release.

When you add an acquire, add the test that fails if its release path is
skipped: a fetch that rejects, a promise that never settles, or a throw
between the acquire and the release. A release path with no test is the same
as no release path, because the next person to add an early return will not
know it was there.

### A ref cleared by the last of several chained timers

`toggleInFlightRef` in `src/components/PreviewArrow.res` is set on click and
cleared by the third of three chained `setTimeout`s. It survives unmount today
only because the component happens to stay mounted; the clearing is racing
whatever else is scheduled, not the thing that set it.

If you touch that file: clear the ref where you set it, in an effect cleanup or
a single timer the component owns. A timer chain is not an ownership story, and
the last of three is not "when it is safe".

## A probe that passes is a probe you have not yet read

If the assertion cannot fail in the case you are testing, the pass means
nothing. Before trusting a probe, check that it can fail: that the input it
needs actually arrived, that the element it reads actually exists, and that a
bad result would have shown as a bad result rather than as an empty list.

Dec 29: a probe imported a tour with a raw `setInputFiles` and a sleep, ended
with zero scenes, found the Publish button correctly disabled, timed out in a
try/catch and reported **success**. It measured nothing for four minutes and
would have been quoted as evidence.

## Read the durations before the failures

A shard that takes twice as long as its siblings is a shard that timed out, and
its failures are the ones that look like timeouts. Check the job durations
before believing the failure count.

Dec 29: a full run reported 51 failures against a 35-failure baseline. Its shard
6 took 32.2 minutes where the others took 15-18, and it was sharing runners with
two other runs of the same branch. The number was real; the meaning was not.

## A failure with no baseline is unmeasured, not new

A diff against a run that never executed part of the suite lies in the direction
of alarm. If the baseline cancelled a shard, everything that shard covers is
"new" by construction.

Dec 29: 16 of 19 apparently-new failures came from shard 6, which the baseline
run had cancelled. Listed as new, they read as a regression; listed as
unmeasured, they read as a gap in the baseline.

## A full-suite run runs alone: nothing else starts while it is in flight

A full run is the scarce instrument that decides whether anything ships, so from
the moment it is dispatched until it concludes, nothing else is dispatched on
this repository - not a focused run, not a one-spec check, not a re-run of a
shard. "Focused runs may overlap" was the earlier wording and it was wrong:
a focused run here is a build plus six browser shards, so five of them alongside
a full suite is thirty-odd jobs competing with the one that matters, and the
result is a suite that fails in ways no commit explains - viewers that never
mount, locators timing out at fifteen seconds, specs failing in clusters that
share nothing but a machine.

The 45-versus-35 comparison on 2026-12-29 was produced that way and could not be
read. A number that costs a re-run to interpret is worse than no number: it
invites a verdict on evidence that is about the runners, not the code.

## Build what you committed, not what is on disk

"It compiles" and "the tests pass" are claims about a commit, so check the tree
is clean before you make them: `git status --porcelain` with no modified tracked
files. A working tree that compiles proves nothing about the commit you are
about to push.

Today's example: the degenerate-pair link fix was staged without its call site -
`HotspotLineDrawing.res` was left modified and never added - so the working tree
compiled, the commit did not, and the gap only surfaced during a rebase. Same
class as "main is at X" read from a stale worktree: a statement about an artifact
nobody has.

## Ask the remote, not the worktree

Any statement about what is on `main` comes from `git ls-remote origin main`, or
from the hash in `FETCH_HEAD` after an explicit fetch of that ref. It never comes
from `origin/main`, from a worktree, or from a commit's own diff. A
remote-tracking ref is a cache, and a cache can be older than you think: a
sandbox or container that restores from a saved snapshot brings its `.git` back
as it was when the snapshot was taken.

Two of us lost time to this on the same day, in two shapes:

- A commit's file list read as a merge's contents. A commit that touches two
  files says what that commit did, not what merging a branch brought in.
- `origin/main` read as "main moved backwards". The clone had been restored from
  a snapshot taken before that day's merges, so `git worktree add ... origin/main`
  cut a branch from a commit that was an ancestor of the real head. Nothing was
  wrong with main: `git ls-remote origin main` named the real head, and
  `git merge-base --is-ancestor <old> <head>` confirmed the old commit was simply
  older.

The habit that prevents both: before cutting a branch or a worktree off `main`,
fetch the ref explicitly and read it back.

```
git fetch origin main '+refs/heads/main:refs/remotes/origin/main'
git rev-parse --short origin/main
```

## A run without a working stack is a harness failure, not a result

Global setup checks the path the browser actually takes - the dev server's
`/api/health`, not only the backend's own `/health` - and fails in seconds with
the port it tried. If a run fails there, it is a harness failure: do not read its
shard results as red tests, do not compare its names against a baseline, and do
not close or open anything on them. Fix the stack and dispatch again.

The same rule covers a shard that reports success having run nothing, and a
shard that hit the job timeout: a gate that did not measure the app has not
measured anything, in either direction. Say which it was, plainly, before any
number from it is used.

## A harness that swallows its own failure is worse than no harness

Three fake greens in one day: shards that ran no tests, a run that died on a
dead proxy, and a probe that reported `passed` while logging three
`LOAD_ERROR` lines - because the probe caught the failed import and continued.
Each one produced a result that looked trustworthy.

So:

- A probe or spec that waits for a condition must fail when the thing it
  exists to detect happens. If a helper catches an error to keep going, the
  caller asserts afterwards that no such error was logged.
- A run whose setup did not get a working stack is a harness failure, not a
  test result, green or red.
- When reading a run, check that the shard actually executed tests before
  reading its conclusion.

## A counter is itself a probe

Tonight three counters measured the wrong thing before they measured the
right one: all-target listeners (counted churn on detached nodes), then
`ctx.loseContext` (WebGL exposes it on the extension, not the context), then
`getExtension` on WebGL1 only (WebGL2 contexts were invisible). Each produced
a confident trend that was wrong.

Before believing a trend from a counter, run it against a case whose answer
you already know.

## A guard whose condition cannot be true

Four bugs in one day had the same shape: a guard written correctly for one
situation and then asked about another, so its condition could never hold and
the app quietly refused to do something.

- The pan dead zone was centred on the toolbar button, so a pointer on the
  stage was always outside it.
- The follow loop's pan sat inside `if s.isLinking`, so normal-mode panning
  could never reach it.
- The swap invariant asked `isViewerReadyForScene` about the spare layer, and
  that predicate requires the active viewer - so every scene switch was
  refused and the sidebar stopped changing rooms.
- The publish gate read a `roomsUnnamed` captured at render, so a room named
  just before the click still counted as unnamed.

None of them threw. Each looked correct in review and failed by refusing.

So: **every guard gets two tests** - one that proves the condition can be true
(the happy path that satisfies it) and one that proves it blocks. A guard with
only a blocking test is a guard nobody has ever seen open, and a guard whose
happy path is impossible is a feature switched off.
