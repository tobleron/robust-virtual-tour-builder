// @vitest-environment jsdom
// tests/unit/HeadingOutline_v.test.res
// The sidebar list is top-level content under the page h1, so a scene name must
// be an h2. It used to be an h4 and then an h3, which skipped levels for a
// screen reader user navigating by heading.

open Vitest
open ReBindings
open Types

let loadSceneList = async () => {
  let m = await %raw(`import('../../src/components/SceneList.bs.js')`)
  m["make"]
}

module WrappedSceneList = {
  @react.component
  let make = (~mockState: Types.state, ~mockDispatch: Actions.action => unit, ~sceneListCmp) => {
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
            {React.createElement(sceneListCmp, Object.make())}
          </AppContext.UiSliceProvider>
        </AppContext.SceneSliceProvider>
      </AppContext.GlobalProvider>
    </AppContext.DispatchProvider>
  }
}

describe("heading outline", () => {
  testAsync("a scene name is an h2, so no heading level is skipped", async t => {
    let container = Dom.createElement("div")
    Dom.appendChild(Dom.documentBody, container)

    let scene = (id, name): scene => {
      {
        id,
        name,
        file: Url(""),
        tinyFile: None,
        originalFile: None,
        hotspots: [],
        category: "test",
        floor: "1",
        label: "",
        quality: None,
        colorGroup: None,
        _metadataSource: "manual",
        categorySet: false,
        labelSet: false,
        isAutoForward: false,
        sequenceId: 0,
      }
    }

    let mockState = TestUtils.createMockState(
      ~scenes=[scene("1", "001_Scene_1"), scene("2", "002_Scene_2")],
      ~activeIndex=0,
      (),
    )
    let sceneListCmp = await loadSceneList()
    let root = ReactDOMClient.createRoot(container)
    ReactDOMClient.Root.render(
      root,
      <WrappedSceneList mockState mockDispatch={_ => ()} sceneListCmp />,
    )
    await Promise.make((resolve, _) => {
      let _ = Window.setTimeout(() => resolve(), 60)
    })

    let headings = JsHelpers.from(Dom.querySelectorAll(container, "h1, h2, h3, h4, h5, h6"))
    t
    ->expect(headings->Belt.Array.map(el => Dom.tagName(el)->String.toLowerCase))
    ->Expect.toEqual(["h2", "h2"])

    let skipped = JsHelpers.from(Dom.querySelectorAll(container, "h3, h4, h5, h6"))
    t->expect(Array.length(skipped))->Expect.toBe(0)

    let unmount: 'r => unit = %raw(`root => root.unmount()`)
    unmount(root)
    Dom.removeElement(container)
  })
})
