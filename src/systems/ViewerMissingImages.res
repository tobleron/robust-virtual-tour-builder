/* Scene images that the browser has told us it cannot load. The viewer checks
   this before handing a URL to pannellum: a missing image used to make the load
   fail, and a failed load took the whole tour off the screen - the active room
   would not move on, so a broken room hid every healthy one behind it.

   A URL is marked when an image probe for it fails and cleared as soon as a
   probe for it succeeds, so restoring the file brings the room back.

   `verified` remembers the addresses an image probe has already loaded. The
   load path probes an address before starting a transition, and probing a
   panorama that has already loaded once would only add a round trip to every
   room change, so a verified address goes straight to the viewer. */

let missing: ref<Belt.Set.String.t> = ref(Belt.Set.String.empty)
let verified: ref<Belt.Set.String.t> = ref(Belt.Set.String.empty)

let mark = (url: string) =>
  if url != "" {
    missing := missing.contents->Belt.Set.String.add(url)
    verified := verified.contents->Belt.Set.String.remove(url)
  }

let clear = (url: string) =>
  if url != "" {
    missing := missing.contents->Belt.Set.String.remove(url)
    verified := verified.contents->Belt.Set.String.add(url)
  }

let markVerified = (url: string) =>
  if url != "" {
    verified := verified.contents->Belt.Set.String.add(url)
  }

let isMissing = (url: string): bool => missing.contents->Belt.Set.String.has(url)

let isVerified = (url: string): bool => verified.contents->Belt.Set.String.has(url)

let reset = () => {
  missing := Belt.Set.String.empty
  verified := Belt.Set.String.empty
}
