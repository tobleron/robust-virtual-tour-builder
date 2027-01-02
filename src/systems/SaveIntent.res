/* Whether this tab holds a change a person made.

   The autosave used to decide from the state: a revision counter, then a
   comparison of the encoded payload. Both are inferences, and both were wrong
   in the same direction - loading a tour changes the state on its own (a scene
   is activated, room names are normalised, a draft is restored), so a tab that
   nobody had touched still looked like it had something to save. It then posted
   a snapshot, advanced the server's version and made the tab that held the real
   edit stale.

   Intent is not something to infer. A change a person made marks this flag; a
   load clears it; a successful save clears it. Autosave and the flush on hide
   both check it, so a tab that has not been touched cannot write, whatever the
   state does underneath it. */

/* THE RULE, so it is not re-learned by whoever edits this next:

   "Clean" may only ever mean *this tab holds no change a person made*. Nothing
   else may set it. Any path that puts work from elsewhere into the tour - a
   draft restored from this device, a snapshot, an import - ends by marking
   intent dirty, because the work on screen is not yet on the server and the
   badge must not call it saved. The load path is the only thing allowed to
   clear it, and only for the copy the server just handed over.

   Three separate defects have come from breaking this: the dashboard wrote a
   snapshot on load, a publish gate bypassed normalization, and a restored draft
   was applied and reported as saved while the server still held the old copy.
   If you are adding a caller that applies work, call applyFromElsewhere below
   rather than setting the flag yourself. */
let dirty: ref<bool> = ref(false)

let markDirty = () => dirty := true

/* The only way a save may clear intent: for the payload it actually sent.
   If the person changed something while the request was in flight, the copy on
   screen is no longer the copy that was sent, so the tab stays dirty and the
   next save takes the difference. Clearing unconditionally here is how an edit
   made during a save was marked clean and never sent - and that needs no draft
   and no restore, just a slow connection and a person typing.

   An empty signature means the caller could not say what it sent, and an
   unprovable clear is not a clear. */
let clearIfUnchanged = (~sentSignature: string, ~currentSignature: string) => {
  if sentSignature != "" && sentSignature == currentSignature {
    dirty := false
  }
}

/* The load path's clear: the copy the server just handed over. It is the only
   caller allowed to clear without proving anything, because there is nothing on
   screen that the server did not send.

   "Without proving anything" turned out to be the bug. A load that brings back
   exactly what is already on screen has not replaced anyone's work, so there is
   nothing to forgive: clearing there threw away the intent behind a rename made
   moments earlier, and the autosave then decided there was nothing to save. The
   load clears only when it actually replaced the work, which is the case this
   function was written for. */
let clear = () => dirty := false

let clearUnlessSameContent = (~before: string, ~after: string) =>
  if before != after {
    dirty := false
  }
/* Did a person change something since a given moment?
   This is a different question from "is the tab dirty", and confusing the two
   cost a green head: the load path and the draft restore both mark the tab dirty
   for their own reasons, so a guard that asked `isDirty` skipped a legitimate
   restore and told the person their work had not been restored. Only actions a
   person performs count here, and only this counter answers "has a person edited
   since this load started". */
let personEdits: ref<int> = ref(0)

let markPersonEdit = () => personEdits := personEdits.contents + 1

let personEditCount = () => personEdits.contents

let personEditedSince = (count: int) => personEdits.contents != count

/* When the project now being opened was asked for.

   The question a late load has to answer is not "did anyone edit since the last
   load" - that cannot tell an edit made while waiting for this load from one
   made about the tour it is replacing, so a name typed before the person opened
   another project would follow them into it. It is "did a person edit since this
   load was asked for": those edits are about the screen the load is about to
   change, and the ones before it are about the tour being left behind. */
let loadRequestEdits: ref<int> = ref(0)

/* Name edits are counted separately because they are the only edit a late load
   may be told to keep: a person typing a name while the project's response is
   in flight is naming the screen they are looking at, and the copy arriving must
   not overwrite it. A scene edit made in that window says nothing about the
   name, and the incoming project's name still wins. */
let nameEdits: ref<int> = ref(0)

let loadRequestNameEdits: ref<int> = ref(0)

let markNameEdit = () => nameEdits := nameEdits.contents + 1

/* Every write is recorded with the caller that made it. A second request after
   the person typed moves the mark past their edit, and the load then reads the
   name as older than the request and adopts the payload's. Two of these where
   one is expected is the whole story of a name that survives alone and not
   under load, so the log has to say who wrote it. */
let markLoadRequest = (~caller: string) => {
  loadRequestEdits := personEdits.contents
  loadRequestNameEdits := nameEdits.contents
  let _ = %raw(`(function (g) {
    try {
      var w = window;
      var h = w.__VTB_NAME_FIELD__ || (w.__VTB_NAME_FIELD__ = []);
      h.push(g);
      if (h.length > 2000) h.shift();
    } catch (e) {}
    return 0;
  })`)({
    "kind": "loadRequest",
    "caller": caller,
    "personEdits": personEdits.contents,
    "nameEdits": nameEdits.contents,
  })
}

let personEditedSinceLoadRequest = () => personEdits.contents != loadRequestEdits.contents

let nameEditedSinceLoadRequest = () => nameEdits.contents != loadRequestNameEdits.contents

let isDirty = () => dirty.contents

/* The guarded door for anything that applies work the server did not hand over in
   this load. It marks the tour unsaved on purpose: the caller cannot get this
   wrong by forgetting, which is the point. */
let applyFromElsewhere = () => dirty := true
