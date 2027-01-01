# Viewer lifecycle, written down before it is changed

Re-verified against the tree at `d3a72790` on 1 January 2027, because a document
about ownership is only worth the commit it describes. Two corrections to the
first version are marked below.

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
   container. Two places call it, `SceneLoader.res:21` and
   `SceneLoaderSupport.res:229`, and both go through
   `ViewerSystem.Adapter.initialize`, which is a one-line delegation. Nothing in
   `src/` calls `ViewerAdapter.initialize` directly.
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

| site | why | clears the pool registration |
| --- | --- | --- |
| `ViewerPool.reset()` | the project is being replaced; every pooled instance goes | yes, in its own rebuild (`instance: None`) |
| `ViewerManagerCleanup.res:12` | the manager is tearing down | no |
| `ViewerManagerSceneLoad.res:29` | a new viewer is about to take the container | no |
| `SceneLoaderSupport.res:173` | the scene's viewport is being rebuilt | no |
| `SceneTransition.res:145` | the old slot's viewer after a swap | yes, `Pool.clearInstance` on the next line |

Four of the five go through `ViewerSystem.Adapter.destroy`, which is a one-line
delegation to `ViewerAdapter.destroy` (ViewerSystem.res:28-30). The fifth,
`ViewerPool.reset`, calls `ViewerAdapter.destroy` directly. So this is one
implementation reached from five places, not two implementations.

### Which path is the real one

Neither of the two names is a second path, so there is nothing here to merge:

- `ViewerAdapter.destroy` is the implementation, and the only one.
- `ViewerSystem.Adapter.destroy` is a one-line delegation to it.
- `ViewerPool.reset` is the only site that bypasses the delegation and calls the
  implementation directly. That is a naming inconsistency, not a second
  behaviour, and it is the only thing a consolidation here could tidy.

There is a third name that is not a path at all: `ViewerSystem.destroyViewer`
(ViewerSystem.res:211) is a second alias of the same delegation. Its only caller
is `tests/unit/PannellumLifecycle_v.test.res:24`; nothing in `src/` uses it. That
is the one piece of dead weight on this surface, and deleting it means changing
one unit test to call `Adapter.destroy` instead.

## What the five sites do not do

- ~~They do not clear the pool's registration.~~ Corrected: two of the five do.
  `ViewerPool.reset` clears it as part of its own rebuild, and
  `SceneTransition.res:146` calls `ViewerPool.clearInstance` on the line after
  the destroy. The other three - `ViewerManagerCleanup`,
  `ViewerManagerSceneLoad`, `SceneLoaderSupport` - destroy an instance and leave
  the slot pointing at it until something calls `registerInstance` again, so
  `ViewerPool.getActiveViewer()` can return a viewer whose `__destroyed` is true
  in that window. `getActiveViewer` is read from `Main.res`, `ReactHotspotLayer`,
  `ReturnPrompt`, `UtilityBar` and `ViewerManagerLifecycle`, so the window is not
  theoretical, though whether it has produced a bug is not something this
  document claims.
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
