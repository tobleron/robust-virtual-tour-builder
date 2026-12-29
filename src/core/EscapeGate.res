/* One Escape press belongs to one layer. A marker menu closes itself on the
   press and marks it here, so the global handler knows that press is spent
   without having to read defaultPrevented - which other listeners in the app
   set for their own reasons, and which made the global handler ignore presses
   it should have acted on (a pending waypoint, for one). */
let consumedAt = ref(0.0)

let consume = () => consumedAt := Date.now()

/* Reading the mark consumes it: one press belongs to one layer, and the next
   press - however fast it follows - is a new press. A stored timestamp that
   every later press compared against swallowed a second Escape pressed within
   the window, which is a thing people do. */
let takeConsumed = () => {
  let consumed = Date.now() -. consumedAt.contents < 250.0
  if consumed {
    consumedAt := 0.0
  }
  consumed
}
