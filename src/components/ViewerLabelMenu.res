/* src/components/ViewerLabelMenu.res */

@react.component
let make = React.memo((
  ~scenesLoaded,
  ~isLinking,
  ~simActive=false,
  ~isSystemLocked=false,
  ~isTeasing=false,
) => {
  let state = AppContext.useAppState()
  let canMutateProject = Capability.useCapability(CanMutateProject)
  let (isLabelMenuOpen, setIsLabelMenuOpen) = React.useState(_ => false)
  let (tooltipCooldown, setTooltipCooldown) = React.useState(_ => false)
  let isMovingHotspot = switch state.movingHotspot {
  | Some(_) => true
  | None => false
  }
  let isDisabled =
    !scenesLoaded ||
    !canMutateProject ||
    isLinking ||
    simActive ||
    isSystemLocked ||
    isTeasing ||
    isMovingHotspot

  /* The menu acts on the active scene. Snapshot which scene that is when the
     menu opens, so a selection change while it is open cannot move the target
     out from under the user. */
  let (targetSceneId, setTargetSceneId) = React.useState(_ => None)
  let currentSceneId = Belt.Array.get(SceneInventory.getActiveScenes(state.inventory, state.sceneOrder), state.activeIndex)->Option.map(s => s.id)

  /* handleMenuOpenChange is memoised with no deps, so it keeps the closure it
     was built with. Read the live scene id through a ref instead: the captured
     one is whatever was active when this component first mounted, which is why
     the menu used to rename the previous room. */
  let currentSceneIdRef = React.useRef(currentSceneId)
  currentSceneIdRef.current = currentSceneId

  let activeScenes = SceneInventory.getActiveScenes(state.inventory, state.sceneOrder)
  let snapshotIndex = switch targetSceneId {
  | Some(id) => activeScenes->Belt.Array.getIndexBy(s => s.id == id)
  | None => None
  }

  let handleMenuOpenChange = React.useMemo0(() =>
    isOpen => {
      if isOpen {
        setTargetSceneId(_ => currentSceneIdRef.current)
      }
      setIsLabelMenuOpen(_ => isOpen)
      if !isOpen {
        setTooltipCooldown(_ => true)
        let _ = setTimeout(
          () => {
            setTooltipCooldown(_ => false)
          },
          500,
        )
      }
    }
  )

  <Shadcn.DropdownMenu open_=isLabelMenuOpen onOpenChange={handleMenuOpenChange}>
    <Tooltip
      content="Set scene label"
      alignment=#Right
      disabled={isDisabled || isLabelMenuOpen || tooltipCooldown}
    >
      <Shadcn.DropdownMenu.Trigger asChild=true>
        <Shadcn.Button
          size="icon"
          variant="ghost"
          className="viewer-control viewer-control--orb viewer-control--utility viewer-control--label viewer-control--danger"
          disabled=isDisabled
          /* The tooltip is a visual hint, not an accessible name: the button is
             icon-only, so a keyboard user landed on a nameless "button". */
          ariaLabel="Set scene label"
        >
          <LucideIcons.Hash size=18 strokeWidth=3.0 />
        </Shadcn.Button>
      </Shadcn.DropdownMenu.Trigger>
    </Tooltip>
    <Shadcn.DropdownMenu.Content
      side="right"
      align="start"
      sideOffset=12
      className="p-0 bg-white rounded-2xl shadow-2xl border border-slate-200 z-[30000]"
    >
      <LabelMenu
        onClose={() => handleMenuOpenChange(false)}
        sceneIndex=?snapshotIndex
      />
    </Shadcn.DropdownMenu.Content>
  </Shadcn.DropdownMenu>
})
