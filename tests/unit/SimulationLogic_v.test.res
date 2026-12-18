/* tests/unit/SimulationLogic_v.test.res */
open Vitest
open Types
open Simulation.Logic

describe("SimulationLogic", () => {
  let createHotspot = (target, _isReturn) => {
    linkId: "l-" ++ target,
    yaw: 0.0,
    pitch: 0.0,
    target,
    targetSceneId: Some(target),
    targetYaw: Some(10.0),
    targetPitch: Some(20.0),
    targetHfov: Some(90.0),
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

  let baseScene = {
    id: "s1",
    name: "Scene 1",
    file: Url(""),
    tinyFile: None,
    originalFile: None,
    hotspots: [],
    category: "",
    floor: "",
    label: "",
    quality: None,
    colorGroup: None,
    _metadataSource: "",
    categorySet: false,
    labelSet: false,
    isAutoForward: false,
    sequenceId: 0,
    arrivalView: None,
  }

  test("getNextMove returns Move when a link is found", t => {
    let scene1: scene = {
      ...baseScene,
      id: "s1",
      name: "Scene 1",
      hotspots: [createHotspot("Scene 2", false)],
    }
    let scene2: scene = {...baseScene, id: "s2", name: "Scene 2", hotspots: []}

    let state = TestUtils.createMockState(~scenes=[scene1, scene2], ~activeIndex=0, ())
    let state = {
      ...state,
      simulation: {
        ...state.simulation,
        visitedLinkIds: ["A01"],
      },
    }

    let move = getNextMove(state)
    switch move {
    | Move(m) => {
        t->expect(m.targetIndex)->Expect.toBe(1)
        t->expect(m.yaw)->Expect.toBe(10.0)
        t->expect(m.pitch)->Expect.toBe(20.0)
      }
    | _ => t->expect("Move")->Expect.toBe("Something else")
    }
  })

  test("getNextMove handles viewFrame when present", t => {
    let hotspot = {
      ...createHotspot("Scene 2", false),
      viewFrame: Some({yaw: 45.0, pitch: -10.0, hfov: 80.0}),
    }
    let scene1: scene = {
      ...baseScene,
      id: "s1",
      name: "Scene 1",
      hotspots: [hotspot],
    }
    let scene2: scene = {...baseScene, id: "s2", name: "Scene 2", hotspots: []}

    let state = TestUtils.createMockState(~scenes=[scene1, scene2], ~activeIndex=0, ())
    let state = {
      ...state,
      simulation: {
        ...state.simulation,
        visitedLinkIds: ["A01"],
      },
    }

    let move = getNextMove(state)
    switch move {
    | Move(m) => {
        t->expect(m.yaw)->Expect.toBe(45.0)
        t->expect(m.pitch)->Expect.toBe(-10.0)
        t->expect(m.hfov)->Expect.toBe(80.0)
      }
    | _ => t->expect("Move")->Expect.toBe("Something else")
    }
  })

  test("getNextMove handles viewFrame fallback for links", t => {
    let hotspot = {
      linkId: "l-Scene 1",
      yaw: 0.0,
      pitch: 0.0,
      target: "Scene 1",
      targetSceneId: Some("Scene 1"),
      targetYaw: Some(10.0),
      targetPitch: Some(20.0),
      targetHfov: Some(90.0),
      startYaw: None,
      startPitch: None,
      startHfov: None,
      viewFrame: Some({yaw: 111.0, pitch: 222.0, hfov: 90.0}),
      waypoints: None,
      displayPitch: None,
      transition: None,
      duration: None,
      isAutoForward: None,
      sequenceOrder: None,
    }
    // We need an unvisited path from Scene 1 so it doesn't complete the tour immediately
    let scene1: scene = {
      ...baseScene,
      id: "s1",
      name: "Scene 1",
      hotspots: [createHotspot("Scene 3", false)],
    }
    let scene2: scene = {
      ...baseScene,
      id: "s2",
      name: "Scene 2",
      hotspots: [hotspot],
    }
    let scene3: scene = {...baseScene, id: "s3", name: "Scene 3", hotspots: []}

    let state = TestUtils.createMockState(~scenes=[scene1, scene2, scene3], ~activeIndex=1, ())
    let state = {
      ...state,
      simulation: {
        ...state.simulation,
        visitedLinkIds: ["A01", "A02"], // Scene 3 remains unvisited
      },
    }

    let move = getNextMove(state)
    switch move {
    | Move(m) => {
        t->expect(m.yaw)->Expect.toBe(0.0)
        t->expect(m.hfov)->Expect.toBe(90.0)
      }
    | _ => t->expect("Move")->Expect.toBe("Something else")
    }
  })

  test("getNextMove handles chain skipping and gathers extra visited scenes", t => {
    let scene1: scene = {
      ...baseScene,
      id: "s1",
      name: "Scene 1",
      hotspots: [createHotspot("Scene 2", false)],
    }
    // Scene 2 is auto-forward (bridge)
    let scene2: scene = {
      ...baseScene,
      id: "s2",
      name: "Scene 2",
      isAutoForward: true,
      hotspots: [createHotspot("Scene 3", false)],
    }
    let scene3: scene = {...baseScene, id: "s3", name: "Scene 3", hotspots: []}

    let state = TestUtils.createMockState(~scenes=[scene1, scene2, scene3], ~activeIndex=0, ())
    let state = {
      ...state,
      simulation: {
        ...state.simulation,
        visitedLinkIds: [], // No links visited yet - should navigate to scene 2, skip to 3
        skipAutoForwardGlobal: true,
      },
    }

    let move = getNextMove(state)
    switch move {
    | Move(m) => {
        t->expect(m.targetIndex)->Expect.toBe(2) // Skipped scene 2, landed on 3
        // triggerActions should include the link we're traversing (scene 1 → scene 2)
        t->expect(m.triggerActions)->Expect.toContainEqual(AddVisitedLink("l-Scene 2"))
      }
    | _ => t->expect("Move")->Expect.toBe("Something else")
    }
  })

  test("getNextMove synchronizes activeTimelineStepId", t => {
    let scene1: scene = {
      ...baseScene,
      id: "s1",
      name: "Scene 1",
      hotspots: [createHotspot("Scene 2", false)],
    }
    let scene2: scene = {...baseScene, id: "s2", name: "Scene 2", hotspots: []}

    let timelineItem = {
      id: "t1",
      linkId: "l-Scene 2",
      sceneId: "s1",
      targetScene: "Scene 2",
      transition: "",
      duration: 0,
    }

    let state = TestUtils.createMockState(~scenes=[scene1, scene2], ~activeIndex=0, ())
    let state = {
      ...state,
      timeline: [timelineItem],
    }

    let move = getNextMove(state)
    switch move {
    | Move(m) =>
      t
      ->expect(m.triggerActions)
      ->Expect.toContainEqual(SetActiveTimelineStep(Some("t1")))
    | _ => t->expect("Move")->Expect.toBe("Something else")
    }
  })

  test("getNextMove returns Complete when returned to start and no new paths", t => {
    let scene1: scene = {
      ...baseScene,
      id: "s1",
      name: "Scene 1",
      hotspots: [createHotspot("Scene 2", false)],
    }
    let scene2: scene = {
      ...baseScene,
      id: "s2",
      name: "Scene 2",
      hotspots: [createHotspot("Scene 1", true)],
    }

    let state = TestUtils.createMockState(~scenes=[scene1, scene2], ~activeIndex=1, ())
    let state = {
      ...state,
      simulation: {
        ...state.simulation,
        visitedLinkIds: ["l-Scene 2", "l-Scene 1"], // Both links visited
      },
    }

    let move = getNextMove(state)
    switch move {
    | Complete(c) => t->expect(c.reason)->Expect.toBe("returned_to_start")
    | _ => t->expect("Complete")->Expect.toBe("Something else")
    }
  })

  test("getNextMove returns Move if returned to start but new paths exist", t => {
    let scene1: scene = {
      ...baseScene,
      id: "s1",
      name: "Scene 1",
      hotspots: [createHotspot("Scene 2", false), createHotspot("Scene 3", false)],
    }
    let scene2: scene = {
      ...baseScene,
      id: "s2",
      name: "Scene 2",
      hotspots: [createHotspot("Scene 1", true)],
    }
    let scene3: scene = {
      ...baseScene,
      id: "s3",
      name: "Scene 3",
      hotspots: [],
    }

    let state = TestUtils.createMockState(~scenes=[scene1, scene2, scene3], ~activeIndex=1, ())
    let state = {
      ...state,
      simulation: {
        ...state.simulation,
        visitedLinkIds: ["A01", "A02"], // Scene 3 is NOT visited
      },
    }

    let move = getNextMove(state)
    switch move {
    | Move(m) => t->expect(m.targetIndex)->Expect.toBe(0)
    | _ => t->expect("Move")->Expect.toBe("Something else")
    }
  })

  test("getNextMove returns Complete when no reachable scenes", t => {
    let scene1: scene = {
      ...baseScene,
      id: "s1",
      name: "Scene 1",
      hotspots: [],
    }

    let state = TestUtils.createMockState(~scenes=[scene1], ~activeIndex=0, ())

    let move = getNextMove(state)
    switch move {
    | Complete(c) => t->expect(c.reason)->Expect.toBe("no_reachable_scenes")
    | _ => t->expect("Complete")->Expect.toBe("Something else")
    }
  })

  test("getNextMove returns Complete when invalid active index", t => {
    let state = TestUtils.createMockState(~scenes=[], ~activeIndex=0, ())

    let move = getNextMove(state)
    switch move {
    | Complete(c) => t->expect(c.reason)->Expect.toBe("invalid_current_scene")
    | _ => t->expect("Complete")->Expect.toBe("Something else")
    }
  })

  test("getNextMove prioritizes unvisited scenes over visited ones", t => {
    let scene1: scene = {
      ...baseScene,
      id: "s1",
      name: "Scene 1",
      hotspots: [createHotspot("Scene 2", false), createHotspot("Scene 3", false)],
    }
    let scene2: scene = {...baseScene, id: "s2", name: "Scene 2", hotspots: []}
    let scene3: scene = {...baseScene, id: "s3", name: "Scene 3", hotspots: []}

    let state = TestUtils.createMockState(~scenes=[scene1, scene2, scene3], ~activeIndex=0, ())
    let state = {
      ...state,
      simulation: {
        ...state.simulation,
        visitedLinkIds: ["l-Scene 2"], // Scene 2 link visited, Scene 3 link NOT visited
      },
    }

    let move = getNextMove(state)
    switch move {
    | Move(m) =>
      // Should pick Scene 3 (index 2) - the unvisited link
      t->expect(m.targetIndex)->Expect.toBe(2)
    | _ => t->expect("Move")->Expect.toBe("Something else")
    }
  })
})
