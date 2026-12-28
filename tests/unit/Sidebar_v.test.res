// @vitest-environment jsdom
// @efficiency: infra-adapter
/* tests/unit/Sidebar_v.test.res */
open Vitest
open ReBindings

%raw(`
(() => {
  globalThis.vi.mock('../../src/components/SceneList.bs.js', () => {
    const React = require('react');
    return {
      make: () => React.createElement('div', { 'data-testid': 'scene-list' }),
    };
  });

  const pmMock = {
    saveProject: globalThis.vi.fn().mockResolvedValue(true),
    loadProject: globalThis.vi.fn(),
  };
  globalThis.pmMock = pmMock;
  globalThis.vi.mock('../../src/systems/ProjectManager.bs.js', () => pmMock);

  const exporterMock = {
    exportTour: globalThis.vi.fn().mockResolvedValue({TAG: 0, _0: undefined}),
  };
  globalThis.exporterMock = exporterMock;
  globalThis.vi.mock('../../src/systems/Exporter.bs.js', () => exporterMock);

  const teaserMock = {
    startAutoTeaser: globalThis.vi.fn().mockResolvedValue(),
    startHeadlessTeaserWithStyle: globalThis.vi.fn().mockResolvedValue(),
  };
  globalThis.teaserMock = teaserMock;
  globalThis.vi.mock('../../src/systems/Teaser.bs.js', () => teaserMock);

  const upMock = {
    processUploads: globalThis.vi.fn().mockResolvedValue({
      qualityResults: [],
      report: {
        totalFiles: 0,
        processed: 0,
        errors: 0,
        duplicates: 0,
        rejected: 0,
        details: []
      }
    }),
  };
  globalThis.upMock = upMock;
  globalThis.vi.mock('../../src/systems/UploadProcessor.bs.js', () => upMock);
})()
`)

module WrappedSidebar = {
  @react.component
  let make = (~mockState: Types.state, ~mockDispatch: Actions.action => unit, ~children) => {
    let sceneSlice: AppContext.sceneSlice = {
      scenes: SceneInventory.getActiveScenes(mockState.inventory, mockState.sceneOrder),
      activeIndex: mockState.activeIndex,
      tourName: mockState.tourName,
      activeYaw: mockState.activeYaw,
      activePitch: mockState.activePitch,
      discoveringTitleCount: mockState.discoveringTitleCount,
    }
    let uiSlice: AppContext.uiSlice = {
      isLinking: mockState.isLinking,
      isTeasing: mockState.isTeasing,
      linkDraft: mockState.linkDraft,
      movingHotspot: mockState.movingHotspot,
      appMode: mockState.appMode,
      logo: mockState.logo,
      preloadingSceneIndex: mockState.preloadingSceneIndex,
    }

    <AppContext.DispatchProvider value=mockDispatch>
      <AppContext.GlobalProvider value=mockState>
        <AppContext.SceneSliceProvider value=sceneSlice>
          <AppContext.UiSliceProvider value=uiSlice>
            {children}
            <ModalContext />
          </AppContext.UiSliceProvider>
        </AppContext.SceneSliceProvider>
      </AppContext.GlobalProvider>
    </AppContext.DispatchProvider>
  }
}

describe("Sidebar", () => {
  let wait = ms =>
    Promise.make((resolve, _) => {
      let _ = Window.setTimeout(() => resolve(), ms)
    })

  let unmountRoot: 'root => unit = %raw(`root => root.unmount()`)

  let loadSidebar = async () => {
    let m = await %raw(`import('../../src/components/Sidebar.bs.js')`)
    m["make"]
  }

  afterEach(() => {
    OperationLifecycle.reset()
    InteractionGuard.clear()
  })

  testAsync("should render sidebar branding and version", async t => {
    let container = Dom.createElement("div")
    Dom.appendChild(Dom.documentBody, container)

    let mockState = State.initialState
    let mockDispatch = _ => ()
    AppStateBridge.registerDispatch(mockDispatch)
    AppStateBridge.updateState(mockState)
    let sidebarCmp = await loadSidebar()

    let root = ReactDOMClient.createRoot(container)
    ReactDOMClient.Root.render(
      root,
      <WrappedSidebar mockState mockDispatch>
        {React.createElement(sidebarCmp, Object.make())}
      </WrappedSidebar>,
    )

    await wait(100)

    let h1 = Dom.querySelector(container, "h1")
    t->expect(Nullable.toOption(h1)->Belt.Option.isSome)->Expect.toBe(true)
    t->expect(Dom.getTextContent(Nullable.getUnsafe(h1)))->Expect.toBe("ROBUST")

    let version = Dom.querySelector(container, ".sidebar-version-line")
    t->expect(Nullable.toOption(version)->Belt.Option.isSome)->Expect.toBe(true)

    unmountRoot(root)
    Dom.removeElement(container)
  })

  testAsync("should update tour name on input change", async t => {
    let container = Dom.createElement("div")
    Dom.appendChild(Dom.documentBody, container)

    let mockState = {...State.initialState, tourName: "Initial Name"}
    let lastAction = ref(None)
    let mockDispatch = action => lastAction := Some(action)
    AppStateBridge.registerDispatch(mockDispatch)
    AppStateBridge.updateState(mockState)
    let sidebarCmp = await loadSidebar()

    let root = ReactDOMClient.createRoot(container)
    ReactDOMClient.Root.render(
      root,
      <WrappedSidebar mockState mockDispatch>
        {React.createElement(sidebarCmp, Object.make())}
      </WrappedSidebar>,
    )

    await wait(100)

    let input = Dom.querySelector(container, "input#project-name-input")
    switch Nullable.toOption(input) {
    | Some(el) =>
      t->expect(Dom.getValue(el))->Expect.toBe("Initial Name")

      // Simulate input change
      ignore(
        %raw(`(inputEl) => {
        const nativeInputValueSetter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, "value").set;
        nativeInputValueSetter.call(inputEl, 'Updated Name');
        inputEl.dispatchEvent(new Event('input', { bubbles: true }));
      }`)(el),
      )
      await wait(400)
    | None => t->expect(false)->Expect.toBe(true)
    }

    t->expect(lastAction.contents)->Expect.toEqual(Some(Actions.SetTourName("Updated Name")))

    unmountRoot(root)
    Dom.removeElement(container)
  })

  testAsync("should disable project name input when isDiscoveringTitle is true", async t => {
    let container = Dom.createElement("div")
    Dom.appendChild(Dom.documentBody, container)

    let mockState = {...State.initialState, discoveringTitleCount: 1}
    let mockDispatch = _ => ()
    AppStateBridge.registerDispatch(mockDispatch)
    AppStateBridge.updateState(mockState)
    let sidebarCmp = await loadSidebar()

    let root = ReactDOMClient.createRoot(container)
    ReactDOMClient.Root.render(
      root,
      <WrappedSidebar mockState mockDispatch>
        {React.createElement(sidebarCmp, Object.make())}
      </WrappedSidebar>,
    )

    await wait(100)

    let input = Dom.querySelector(container, "input#project-name-input")
    switch Nullable.toOption(input) {
    | Some(el) => {
        let isDisabled: bool = %raw(`(el) => el.disabled`)(el)
        let placeholder = Dom.getAttribute(el, "placeholder")->Nullable.toOption->Option.getOr("")
        t->expect(isDisabled)->Expect.toBe(true)
        t->expect(placeholder)->Expect.toBe("Resolving...")
      }
    | None => t->expect(false)->Expect.toBe(true)
    }

    unmountRoot(root)
    Dom.removeElement(container)
  })

  testAsync("should handle 'New' button click with confirmation if scenes exist", async t => {
    let container = Dom.createElement("div")
    Dom.appendChild(Dom.documentBody, container)

    let hotspot: Types.hotspot = {
      linkId: "h1",
      yaw: 0.0,
      pitch: 0.0,
      target: "s2",
      targetSceneId: None,
      targetYaw: None,
      targetPitch: None,
      targetHfov: None,
      startYaw: None,
      startPitch: None,
      startHfov: None,
      viewFrame: None,
      waypoints: None,
      displayPitch: None,
      transition: None,
      duration: None,
      isAutoForward: None,
      sequenceOrder: None,
    }

    let scene: Types.scene = {
      id: "s1",
      name: "Scene 1",
      label: "",
      file: Url(""),
      tinyFile: None,
      originalFile: None,
      hotspots: [hotspot],
      category: "",
      floor: "G",
      quality: None,
      colorGroup: None,
      categorySet: false,
      labelSet: false,
      _metadataSource: "user",
      isAutoForward: false,
      sequenceId: 0,
    }

    let mockState = TestUtils.createMockState(
      ~scenes=[scene],
      ~appMode=Interactive({uiMode: Viewing, navigation: IdleFsm, backgroundTask: None}),
      (),
    )
    let mockDispatch = _ => ()
    AppStateBridge.registerDispatch(mockDispatch)
    AppStateBridge.updateState(mockState)
    let sidebarCmp = await loadSidebar()

    let dispatchedEvent = ref(None)
    let _unsubscribe = EventBus.subscribe(ev => dispatchedEvent := Some(ev))

    let root = ReactDOMClient.createRoot(container)
    ReactDOMClient.Root.render(
      root,
      <WrappedSidebar mockState mockDispatch>
        {React.createElement(sidebarCmp, Object.make())}
      </WrappedSidebar>,
    )

    await wait(100)

    let newBtn = Dom.querySelector(container, "button[aria-label='New']")
    switch Nullable.toOption(newBtn) {
    | Some(btn) => Dom.click(btn)
    | None => t->expect(false)->Expect.toBe(true)
    }

    switch dispatchedEvent.contents {
    | Some(ShowModal(config)) => t->expect(config.title)->Expect.toBe("Create New Project?")
    | _ => t->expect(false)->Expect.toBe(true)
    }

    unmountRoot(root)
    Dom.removeElement(container)
  })

  testAsync("should display processing UI when UpdateProcessing is dispatched", async t => {
    let container = Dom.createElement("div")
    Dom.appendChild(Dom.documentBody, container)

    let mockState = State.initialState
    let mockDispatch = _ => ()
    AppStateBridge.registerDispatch(mockDispatch)
    AppStateBridge.updateState(mockState)
    let sidebarCmp = await loadSidebar()

    let root = ReactDOMClient.createRoot(container)
    ReactDOMClient.Root.render(
      root,
      <WrappedSidebar mockState mockDispatch>
        {React.createElement(sidebarCmp, Object.make())}
      </WrappedSidebar>,
    )

    await wait(100)

    let opId = OperationLifecycle.start(
      ~type_=OperationLifecycle.ProjectLoad,
      ~scope=OperationLifecycle.Blocking,
      ~visibleAfterMs=0,
      (),
    )
    OperationLifecycle.progress(opId, 45.0, ~message="Uploading icons...", ~phase="Upload", ())

    await wait(100)

    let status = Dom.querySelector(container, "[role='status']")
    t->expect(Nullable.toOption(status)->Belt.Option.isSome)->Expect.toBe(true)

    let progressText = Dom.querySelector(container, ".sidebar-progress-percentage")
    t->expect(Dom.getTextContent(Nullable.getUnsafe(progressText)))->Expect.toBe("45%")

    let messageText = Dom.querySelector(container, ".truncate")
    t
    ->expect(Dom.getTextContent(Nullable.getUnsafe(messageText)))
    ->Expect.toBe("Uploading icons...")

    unmountRoot(root)
    Dom.removeElement(container)
  })

  testAsync("should open save dialog with the available save targets", async t => {
    let container = Dom.createElement("div")
    Dom.appendChild(Dom.documentBody, container)

    let mockState = {
      ...State.initialState,
      appMode: Interactive({uiMode: Viewing, navigation: IdleFsm, backgroundTask: None}),
    }
    let mockDispatch = _ => ()
    AppStateBridge.registerDispatch(mockDispatch)
    AppStateBridge.updateState(mockState)
    let sidebarCmp = await loadSidebar()

    let root = ReactDOMClient.createRoot(container)
    ReactDOMClient.Root.render(
      root,
      <WrappedSidebar mockState mockDispatch>
        {React.createElement(sidebarCmp, Object.make())}
      </WrappedSidebar>,
    )

    await wait(100)

    let saveBtn = %raw(`(root) => {
      const buttons = Array.from(root.querySelectorAll('button'));
      return buttons.find(button => (button.textContent || '').trim() === 'Save');
    }`)(container)
    switch Nullable.toOption(saveBtn) {
    | Some(btn) => Dom.click(btn)
    | None => t->expect(false)->Expect.toBe(true)
    }

    await wait(100)

    let saveToServerBtn = %raw(`(root) => {
      const buttons = Array.from(root.querySelectorAll('button'));
      return buttons.find(button => (button.textContent || '').includes('Save to Server'));
    }`)(Dom.documentBody)
    let saveOfflineBtn = %raw(`(root) => {
      const buttons = Array.from(root.querySelectorAll('button'));
      return buttons.find(button => (button.textContent || '').includes('Save Offline'));
    }`)(Dom.documentBody)
    let saveBothBtn = %raw(`(root) => {
      const buttons = Array.from(root.querySelectorAll('button'));
      return buttons.find(button => (button.textContent || '').includes('Save Both'));
    }`)(Dom.documentBody)

    switch Nullable.toOption(saveToServerBtn) {
    | Some(_) => t->expect(true)->Expect.toBe(true)
    | None => t->expect(false)->Expect.toBe(true)
    }
    switch Nullable.toOption(saveOfflineBtn) {
    | Some(_) => t->expect(true)->Expect.toBe(true)
    | None => t->expect(false)->Expect.toBe(true)
    }
    switch Nullable.toOption(saveBothBtn) {
    | Some(_) => t->expect(true)->Expect.toBe(true)
    | None => t->expect(false)->Expect.toBe(true)
    }

    unmountRoot(root)
    Dom.removeElement(container)
  })

  testAsync("should call exportTour when Publish button flow is completed", async t => {
    let container = Dom.createElement("div")
    Dom.appendChild(Dom.documentBody, container)

    let hotspot: Types.hotspot = {
      linkId: "h1",
      yaw: 0.0,
      pitch: 0.0,
      target: "s2",
      targetSceneId: None,
      targetYaw: None,
      targetPitch: None,
      targetHfov: None,
      startYaw: None,
      startPitch: None,
      startHfov: None,
      viewFrame: None,
      waypoints: None,
      displayPitch: None,
      transition: None,
      duration: None,
      isAutoForward: None,
      sequenceOrder: None,
    }

    let scene: Types.scene = {
      id: "s1",
      name: "Scene 1",
      label: "Living room",
      file: Url(""),
      tinyFile: None,
      originalFile: None,
      hotspots: [hotspot],
      category: "",
      floor: "",
      quality: None,
      colorGroup: None,
      categorySet: false,
      labelSet: false,
      _metadataSource: "user",
      isAutoForward: false,
      sequenceId: 0,
    }

    let mockState = TestUtils.createMockState(
      ~scenes=[scene],
      ~appMode=Interactive({uiMode: Viewing, navigation: IdleFsm, backgroundTask: None}),
      (),
    )
    let mockDispatch = _ => ()
    AppStateBridge.registerDispatch(mockDispatch)
    AppStateBridge.updateState(mockState)
    let sidebarCmp = await loadSidebar()

    let root = ReactDOMClient.createRoot(container)
    ReactDOMClient.Root.render(
      root,
      <WrappedSidebar mockState mockDispatch>
        {React.createElement(sidebarCmp, Object.make())}
      </WrappedSidebar>,
    )

    await wait(100)

    let publishBtn = Dom.querySelector(container, "button[aria-label='Publish Tour']")
    switch Nullable.toOption(publishBtn) {
    | Some(btn) => Dom.click(btn)
    | None => t->expect(false)->Expect.toBe(true)
    }

    await wait(80)

    let modalPublishBtn = %raw(`Array.from(document.querySelectorAll('button')).find(btn => btn.textContent?.trim() === 'Publish' && !btn.getAttribute('aria-label'))`)

    switch Nullable.toOption(modalPublishBtn) {
    | Some(btn) => Dom.click(btn)
    | None => t->expect(false)->Expect.toBe(true)
    }

    await wait(80)

    let called = %raw(`globalThis.exporterMock.exportTour.mock.calls.length > 0`)
    t->expect(called)->Expect.toBe(true)

    unmountRoot(root)
    Dom.removeElement(container)
  })

  testAsync("does not publish while a scene has no room name", async t => {
    let container = Dom.createElement("div")
    Dom.appendChild(Dom.documentBody, container)

    let hotspot: Types.hotspot = {
      linkId: "h1",
      yaw: 0.0,
      pitch: 0.0,
      target: "s2",
      targetSceneId: None,
      targetYaw: None,
      targetPitch: None,
      targetHfov: None,
      startYaw: None,
      startPitch: None,
      startHfov: None,
      viewFrame: None,
      waypoints: None,
      displayPitch: None,
      transition: None,
      duration: None,
      isAutoForward: None,
      sequenceOrder: None,
    }

    let scene: Types.scene = {
      id: "s1",
      name: "Scene 1",
      label: "",
      file: Url(""),
      tinyFile: None,
      originalFile: None,
      hotspots: [hotspot],
      category: "",
      floor: "",
      quality: None,
      colorGroup: None,
      categorySet: false,
      labelSet: false,
      _metadataSource: "user",
      isAutoForward: false,
      sequenceId: 0,
    }

    let mockState = TestUtils.createMockState(
      ~scenes=[scene],
      ~appMode=Interactive({uiMode: Viewing, navigation: IdleFsm, backgroundTask: None}),
      (),
    )
    let mockDispatch = _ => ()
    AppStateBridge.registerDispatch(mockDispatch)
    AppStateBridge.updateState(mockState)
    let sidebarCmp = await loadSidebar()

    let root = ReactDOMClient.createRoot(container)
    ReactDOMClient.Root.render(
      root,
      <WrappedSidebar mockState mockDispatch>
        {React.createElement(sidebarCmp, Object.make())}
      </WrappedSidebar>,
    )

    await wait(100)

    let publishBtn = Dom.querySelector(container, "button[aria-label='Publish Tour']")
    switch Nullable.toOption(publishBtn) {
    | Some(btn) => Dom.click(btn)
    | None => t->expect(false)->Expect.toBe(true)
    }

    await wait(80)

    let modalPublishBtn = %raw(`Array.from(document.querySelectorAll('button')).find(btn => btn.textContent?.trim() === 'Publish' && !btn.getAttribute('aria-label'))`)

    /* The mock counts calls across the file, so compare against the count
       taken before this click rather than against zero. */
    let before = %raw(`globalThis.exporterMock.exportTour.mock.calls.length`)
    switch Nullable.toOption(modalPublishBtn) {
    | Some(btn) =>
      t->expect(%raw(`modalPublishBtn.disabled === true`))->Expect.toBe(true)
      Dom.click(btn)
    | None => t->expect(false)->Expect.toBe(true)
    }

    await wait(80)

    let after = %raw(`globalThis.exporterMock.exportTour.mock.calls.length`)
    t->expect(after - before)->Expect.toBe(0)

    unmountRoot(root)
    Dom.removeElement(container)
  })

  testAsync("should call startAutoTeaser when Teaser button is clicked", async t => {
    let container = Dom.createElement("div")
    Dom.appendChild(Dom.documentBody, container)

    // We need enough hotspots to enable Teaser button (>= 3)
    let hotspot: Types.hotspot = {
      linkId: "h1",
      yaw: 0.0,
      pitch: 0.0,
      target: "s2",
      targetSceneId: None,
      targetYaw: None,
      targetPitch: None,
      targetHfov: None,
      startYaw: None,
      startPitch: None,
      startHfov: None,
      viewFrame: None,
      waypoints: None,
      displayPitch: None,
      transition: None,
      duration: None,
      isAutoForward: None,
      sequenceOrder: None,
    }

    let scene: Types.scene = {
      id: "s1",
      name: "Scene 1",
      label: "",
      file: Url(""),
      tinyFile: None,
      originalFile: None,
      hotspots: [hotspot, hotspot, hotspot],
      category: "",
      floor: "",
      quality: None,
      colorGroup: None,
      categorySet: false,
      labelSet: false,
      _metadataSource: "user",
      isAutoForward: false,
      sequenceId: 0,
    }

    let mockState = TestUtils.createMockState(
      ~scenes=[scene],
      ~appMode=Interactive({uiMode: Viewing, navigation: IdleFsm, backgroundTask: None}),
      (),
    )
    let mockDispatch = _ => ()
    AppStateBridge.registerDispatch(mockDispatch)
    AppStateBridge.updateState(mockState)
    let sidebarCmp = await loadSidebar()

    let root = ReactDOMClient.createRoot(container)
    ReactDOMClient.Root.render(
      root,
      <WrappedSidebar mockState mockDispatch>
        {React.createElement(sidebarCmp, Object.make())}
      </WrappedSidebar>,
    )

    await wait(100)

    let teaserBtn = Dom.querySelector(container, "button[aria-label='Create Teaser']")
    switch Nullable.toOption(teaserBtn) {
    | Some(btn) => Dom.click(btn)
    | None => t->expect(false)->Expect.toBe(true)
    }

    await wait(100)

    let modalButtons = Dom.querySelectorAll(Dom.documentBody, "button")
    let generateBtn = ref(None)
    Belt.Array.forEach(
      JsHelpers.from(modalButtons),
      btn => {
        if String.includes(Dom.getTextContent(btn), "Generate Teaser") {
          generateBtn := Some(btn)
        }
      },
    )

    switch generateBtn.contents {
    | Some(btn) => Dom.click(btn)
    | None => t->expect(false)->Expect.toBe(true)
    }

    await wait(100)

    let called = %raw(`globalThis.teaserMock.startHeadlessTeaserWithStyle.mock.calls.length > 0`)
    t->expect(called)->Expect.toBe(true)

    unmountRoot(root)
    Dom.removeElement(container)
  })

  testAsync("should render image upload file input with expected accept types", async t => {
    let container = Dom.createElement("div")
    Dom.appendChild(Dom.documentBody, container)

    let mockState = {
      ...State.initialState,
      appMode: Interactive({uiMode: Viewing, navigation: IdleFsm, backgroundTask: None}),
    }
    let mockDispatch = _ => ()
    AppStateBridge.registerDispatch(mockDispatch)
    AppStateBridge.updateState(mockState)
    let sidebarCmp = await loadSidebar()

    let root = ReactDOMClient.createRoot(container)
    ReactDOMClient.Root.render(
      root,
      <WrappedSidebar mockState mockDispatch>
        {React.createElement(sidebarCmp, Object.make())}
      </WrappedSidebar>,
    )

    await wait(100)

    let inputs = Dom.querySelectorAll(container, "input[type='file']")
    let input = Belt.Array.getBy(
      JsHelpers.from(inputs),
      el => {
        Dom.getAttribute(el, "accept")
        ->Nullable.toOption
        ->Option.getOr("")
        ->String.includes("image/jpeg")
      },
    )
    switch input {
    | Some(el) =>
      let accept = Dom.getAttribute(el, "accept")->Nullable.toOption->Option.getOr("")
      t->expect(accept)->Expect.toBe("image/jpeg,image/png,image/webp")
    | None => t->expect(false)->Expect.toBe(true)
    }

    unmountRoot(root)
    Dom.removeElement(container)
  })
})
