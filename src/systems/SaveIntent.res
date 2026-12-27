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

let dirty: ref<bool> = ref(false)

let markDirty = () => dirty := true
let clear = () => dirty := false
let isDirty = () => dirty.contents
