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

/* Who cleared the flag, and what it was before.
   The reopen defect reached a gate that read `shouldSync: true, dirty: false`
   with the rename on screen, and no amount of reading the callers said which of
   them did it. This records every transition with the name of the caller, in
   order, so the next red prints the clearer instead of narrowing it. Bounded and
   cheap, the same shape as __VTB_SAVE_GATE__. */
let record = (~caller: string, ~was: bool) => {
  let _ = %raw(`(function (c, w, n) {
    try {
      var e = {call: c, was: w, now: n, t: Date.now()};
      var h = window.__VTB_SAVE_INTENT__ || (window.__VTB_SAVE_INTENT__ = []);
      h.push(e);
      if (h.length > 400) h.shift();
      /* Mirrored into sessionStorage as well: a reload replaces the window, and
         the sequence around a reload is exactly what a spec needs to read
         afterwards. Same tab, same origin, so it survives the navigation. */
      try {
        var k = 'vtb.saveIntentLog';
        var s = JSON.parse(sessionStorage.getItem(k) || '[]');
        s.push(e);
        if (s.length > 400) s.shift();
        sessionStorage.setItem(k, JSON.stringify(s));
      } catch (e2) {}
    } catch (e) {}
    return 0;
  })`)(caller, was, dirty.contents)
  ()
}

let markDirty = (~caller: string="unknown") => {
  let was = dirty.contents
  dirty := true
  record(~caller="markDirty<" ++ caller ++ ">", ~was)
}

/* The only way a save may clear intent: for the payload it actually sent.
   If the person changed something while the request was in flight, the copy on
   screen is no longer the copy that was sent, so the tab stays dirty and the
   next save takes the difference. Clearing unconditionally here is how an edit
   made during a save was marked clean and never sent - and that needs no draft
   and no restore, just a slow connection and a person typing.

   An empty signature means the caller could not say what it sent, and an
   unprovable clear is not a clear. */
let clearIfUnchanged = (~caller: string="unknown", ~sentSignature: string, ~currentSignature: string) => {
  if sentSignature != "" && sentSignature == currentSignature {
    let was = dirty.contents
    dirty := false
    record(~caller="clearIfUnchanged<" ++ caller ++ ">", ~was)
  } else {
    record(~caller="clearIfUnchangedRefused<" ++ caller ++ ">", ~was=dirty.contents)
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
let clear = (~caller: string="unknown") => {
  let was = dirty.contents
  dirty := false
  record(~caller="clear<" ++ caller ++ ">", ~was)
}

let clearUnlessSameContent = (~caller: string="unknown", ~before: string, ~after: string) =>
  if before != after {
    let was = dirty.contents
    dirty := false
    record(~caller="clearUnlessSameContent<" ++ caller ++ ">", ~was)
  } else {
    record(~caller="clearUnlessSameContentKept<" ++ caller ++ ">", ~was=dirty.contents)
  }
let isDirty = () => dirty.contents

/* The guarded door for anything that applies work the server did not hand over in
   this load. It marks the tour unsaved on purpose: the caller cannot get this
   wrong by forgetting, which is the point. */
let applyFromElsewhere = (~caller: string="unknown") => {
  let was = dirty.contents
  dirty := true
  record(~caller="applyFromElsewhere<" ++ caller ++ ">", ~was)
}
