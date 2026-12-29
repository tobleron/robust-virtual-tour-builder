/* src/components/HotspotMenuLayer.res */
open EventBus

type hotspotMenuInfo = {
  anchor: Dom.element,
  hotspot: Types.hotspot,
  index: int,
}

@react.component
let make = React.memo(() => {
  let uiSlice = AppContext.useUiSlice()
  let isTeasing = uiSlice.isTeasing
  let (hotspotMenu, setHotspotMenu) = React.useState(_ => None)

  // Force close menu if teaser starts or movement begins
  let appState = AppContext.useAppState()
  let isMovingHotspot = appState.movingHotspot != None

  React.useEffect2(() => {
    if isTeasing || isMovingHotspot {
      setHotspotMenu(_ => None)
    }
    None
  }, (isTeasing, isMovingHotspot))

  // Subscribe to hotspot menu events
  React.useEffect1(() => {
    let unsubscribe = EventBus.subscribe(
      event => {
        switch event {
        | OpenHotspotMenu(payload) if !isTeasing =>
          setHotspotMenu(
            _ => Some({
              anchor: payload["anchor"],
              hotspot: payload["hotspot"],
              index: payload["index"],
            }),
          )
        | _ => ()
        }
      },
    )

    Some(() => unsubscribe())
  }, [isTeasing])

  {
    switch hotspotMenu {
    | Some(menu) =>
      <Shadcn.Popover
        open_={true}
        onOpenChange={isOpen =>
          if !isOpen {
            setHotspotMenu(_ => None)
          }}
      >
        // Radix reads virtualRef.current, so the anchor has to be a ref-shaped
        // object: passing the bare element left .current undefined and the
        // popover opened at the top-left corner, off screen, where the Auto-
        // Forward control could not be clicked at all.
        <Shadcn.Popover.Anchor virtualRef={"current": menu.anchor} />
        <Shadcn.Popover.Content
          side="top"
          sideOffset=12
          className="p-0 border-none shadow-none z-[30000]"
          onEscapeKeyDown={e => {
            /* Close the menu here and mark the key handled: radix's own close
            would also fire, but preventing the default is what tells the
            global Escape handler the press is spent on this layer. */
            ReactEvent.Keyboard.preventDefault(e)
            EscapeGate.consume()
            setHotspotMenu(_ => None)
          }}
        >
          <HotspotActionMenu
            hotspot={menu.hotspot} index={menu.index} onClose={() => setHotspotMenu(_ => None)}
          />
        </Shadcn.Popover.Content>
      </Shadcn.Popover>
    | None => React.null
    }
  }
})
