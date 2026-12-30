# Viewer lifecycle, written down before it is changed

Two pooled viewport slots hold every pannellum viewer:

| slot | container | status when idle |
| --- | --- | --- |
| `primary-a` | `#panorama-a` | `#Active` |
| `primary-b` | `#panorama-b` | `#Background` |

`ViewerPool` (src/systems/Viewer/ViewerPool.res) owns the slots: the array, each
slot's status, its instance, and an armed cleanup timer. `SceneTransition` swaps
which slot is active so the next panorama can render behind the current one;
that swap is the reason there are two slots at all.

## Create

1. `ViewerAdapter.initialize(id, config)` builds the pannellum viewer in a
   container (ViewerSystem.Adapter.initialize is the only caller path used by the
   app).
2. `ViewerPool.registerInstance(containerId, inst)` records it on the slot.
3. The stage handlers are attached: `detachStageHandlers(element, v)` first, then
   `Dom.addEventListener` for mousedown and mouseup on the element, then
   `registerStageHandlers(element, v, down, up, documentUp)` which records all
   three and attaches the document-level mouseup.

The detach-then-attach order is what makes the attach idempotent, and it is why
`registerStageHandlers` has to be the only thing that adds listeners: whatever it
adds, `detachStageHandlers` removes from the same record.

## Destroy

`ViewerAdapter.destroy(v)` is the one implementation. It guards itself: it
returns early if `v.__destroyed` is set, so a second destroy of the same viewer
does nothing.

There are five call sites, and they are not five implementations:

| site | why |
| --- | --- |
| `ViewerPool.reset()` | the project is being replaced; every pooled instance goes |
| `ViewerManagerCleanup.res:12` | the manager is tearing down |
| `ViewerManagerSceneLoad.res:29` | a new viewer is about to take the container |
| `SceneLoaderSupport.res:173` | the scene's viewport is being rebuilt |
| `SceneTransition.res:145` | the old slot's viewer after a swap |

Four of the five go through `ViewerSystem.Adapter.destroy`, which is a one-line
delegation to `ViewerAdapter.destroy`. So this is one implementation reached
from five places, not two implementations.

## What the five sites do not do

- They do not clear the pool's registration. `ViewerPool.clearInstance(cId)`
  exists for that and none of the destroy sites calls it, so a slot can keep
  pointing at a viewer whose `__destroyed` is true. `ViewerPool.getActiveViewer()`
  can then return a destroyed instance.
- ~~They do not detach the stage handlers.~~ Fixed: `ViewerAdapter.destroy` now
  removes the listeners the viewer owns, through the record it carries. That is
  the viewer's own business, so it belongs with the destroy.
- They do not cancel the armed timer, and they do not clear the registration.
  Both stay at the sites that know the slot is finished. A first attempt put the
  pool clear inside the shared teardown and it broke the load path: the loader
  destroys the instance it is about to replace, so clearing that slot left the
  container with no instance and the viewer never became ready
  ("viewer_not_ready", then a test timeout). Reverted, and the reason recorded
  here rather than re-learned.
- The armed cleanup timer is cancelled only by `ViewerPool.reset` and by
  `clearCleanupTimeout`; a timer left armed by one project can fire into the next
  one, which the comment in `reset` records as a real bug that was fixed there.

## What follows for the consolidation

There is nothing to delete here. The work, if it is done, is to make destroy
complete: one function that destroys the viewer, clears its pool registration and
detaches its handlers, called from the five sites. That is a behaviour change on
the teardown path, which is why it is written down before any of it moves.

Not verified here: whether any of the three omissions above has actually caused a
bug in the app. I have not reproduced one, and this document says so rather than
implying the cleanup is urgent.
