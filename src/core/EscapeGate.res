/* One Escape press belongs to one layer. A marker menu closes itself on the
   press and marks it here, so the global handler knows that press is spent
   without having to read defaultPrevented - which other listeners in the app
   set for their own reasons, and which made the global handler ignore presses
   it should have acted on (a pending waypoint, for one). */
let consumedAt = ref(0.0)

let consume = () => consumedAt := Date.now()

let wasJustConsumed = () => Date.now() -. consumedAt.contents < 250.0
