@val external parseIntJs: string => float = "parseInt"

module ReorderDialog = {
  @react.component
  let make = (~currentIndex: int, ~sceneCount: int, ~sceneName: string) => {
    <div className="reorder-scene-panel">
      <div className="reorder-scene-current">
        <span className="reorder-scene-current-label"> {React.string("Selected")} </span>
        <strong className="reorder-scene-current-name"> {React.string(sceneName)} </strong>
      </div>
      <label className="reorder-scene-label" htmlFor="scene-reorder-target-select">
        {React.string("Move scene to")}
      </label>
      <select
        id="scene-reorder-target-select"
        defaultValue={Belt.Int.toString(currentIndex)}
        className="reorder-scene-select"
      >
        {Belt.Array.makeBy(sceneCount, idx => {
          <option key={Belt.Int.toString(idx)} value={Belt.Int.toString(idx)}>
            {React.string("Position " ++ Belt.Int.toString(idx + 1))}
          </option>
        })->React.array}
      </select>
    </div>
  }
}

/* A scene click that lands while navigation is busy is queued by scene id and
   applied as soon as the supervisor is free. Dropping it silently left the
   active scene where it was, and the room-name menu - which acts on the active
   scene - then renamed a scene the user had not clicked. */
let queueNavigationForScene = (~sceneId: string, ~attemptsLeft=25, ~delayMs=200, ()) => {
  let rec retry = (remaining: int) => {
    if remaining > 0 {
      let _ = ReBindings.Window.setTimeout(() => {
        if NavigationSupervisor.isIdle() {
          NavigationSupervisor.requestNavigation(sceneId)
        } else {
          retry(remaining - 1)
        }
      }, delayMs)
      ()
    } else {
      NotificationManager.dispatch({
        id: "",
        importance: Warning,
        context: Operation("scene_click"),
        message: "That scene is still loading. Click it again in a moment.",
        details: None,
        action: None,
        duration: NotificationTypes.defaultTimeoutMs(Warning),
        dismissible: true,
        createdAt: Date.now(),
      })
    }
  }
  retry(attemptsLeft)
}

let handleSceneClick = (
  ~sceneSlice: AppContext.sceneSlice,
  ~uiSlice: AppContext.uiSlice,
  ~canNavigate: bool,
  ~dispatch,
  index,
) => {
  if index == sceneSlice.activeIndex {
    ()
  } else if !canNavigate {
    /* A click on a scene that is not ready yet used to be dropped silently: the
       active scene never moved, and the room-name menu - which acts on the
       active scene - then renamed the scene the user had not clicked. Queue the
       selection by scene id and apply it as soon as navigation is free. */
    let targetId = Belt.Array.get(sceneSlice.scenes, index)->Option.map(s => s.id)
    Logger.debug(
      ~module_="SceneList",
      ~message="SCENE_CLICK_QUEUED_LOCK_HELD",
      ~data=Some({
        "index": index,
        "supervisorStatus": NavigationSupervisor.statusToString(NavigationSupervisor.getStatus()),
      }),
      (),
    )
    targetId->Option.forEach(sceneId => queueNavigationForScene(~sceneId, ()))
  } else {
    Logger.debug(
      ~module_="SceneList",
      ~message="SCENE_SWITCH_CLICKED",
      ~data=Some({"index": index}),
      (),
    )

    if uiSlice.isLinking {
      dispatch(Actions.StopLinking)
    }

    switch Belt.Array.get(sceneSlice.scenes, index) {
    | Some(targetScene) => NavigationSupervisor.requestNavigation(targetScene.id)
    | None => ()
    }
  }
}

let handleDelete = (~canMutateProject: bool, ~getState, ~dispatch, index) => {
  if canMutateProject {
    Logger.info(
      ~module_="SceneList",
      ~message="SCENE_DELETE_REQUESTED_WITH_UNDO",
      ~data=Some({"index": index}),
      (),
    )
    SidebarLogic.handleDeleteSceneWithUndo(index, ~getState, ~dispatch)
  } else {
    Logger.warn(
      ~module_="SceneList",
      ~message="SCENE_DELETE_REJECTED_LOCK_HELD",
      ~data=Some({"index": index}),
      (),
    )
  }
}

let openReorderDialog = (~canMutateProject: bool, ~dispatch, ~scenes, index) => {
  if !canMutateProject {
    Logger.warn(
      ~module_="SceneList",
      ~message="SCENE_REORDER_DIALOG_REJECTED_LOCK_HELD",
      ~data=Some({"index": index}),
      (),
    )
  } else {
    let currentPosition = index + 1
    let sceneName = switch Belt.Array.get(scenes, index) {
    | Some(scene) => TourLogic.formatDisplayLabel(scene)
    | None => "Selected Scene"
    }
    EventBus.dispatch(
      ShowModal({
        title: "Reorder Scene",
        description: Some("Choose a new order position."),
        content: Some(
          <ReorderDialog currentIndex=index sceneCount={Array.length(scenes)} sceneName />,
        ),
        buttons: [
          {
            label: "Confirm",
            class_: "bg-blue-500/20 text-white hover:bg-blue-500/35",
            onClick: () => {
              let selectEl = ReBindings.Dom.getElementById("scene-reorder-target-select")
              switch Nullable.toOption(selectEl) {
              | Some(el) =>
                let rawValue = ReBindings.Dom.getValue(el)
                let parsed = parseIntJs(rawValue)
                if !Float.isNaN(parsed) {
                  let targetIndex = parsed->Float.toInt
                  if targetIndex != index {
                    Logger.info(
                      ~module_="SceneList",
                      ~message="SCENE_REORDER_DIALOG_CONFIRMED",
                      ~data=Some({
                        "from": index,
                        "to": targetIndex,
                        "fromPosition": currentPosition,
                        "toPosition": targetIndex + 1,
                      }),
                      (),
                    )
                    dispatch(Actions.ReorderScenes(index, targetIndex))
                  }
                }
              | None => ()
              }
            },
            autoClose: Some(true), disabled: None,
          },
          {
            label: "Cancel",
            class_: "bg-slate-100/10 text-white hover:bg-white/20",
            onClick: () => (),
            autoClose: Some(true), disabled: None,
          },
        ],
        icon: Some("reorder"),
        allowClose: Some(true),
        onClose: None,
        className: Some("modal-blue modal-reorder-scene"),
      }),
    )
  }
}

let handleClearLinks = (~canMutateProject: bool, ~getState, ~dispatch, index) => {
  if canMutateProject {
    Logger.info(
      ~module_="SceneList",
      ~message="SCENE_CLEAR_LINKS_REQUESTED_WITH_UNDO",
      ~data=Some({"index": index}),
      (),
    )
    SidebarLogic.handleClearLinksWithUndo(index, ~getState, ~dispatch)
  } else {
    Logger.warn(
      ~module_="SceneList",
      ~message="SCENE_CLEAR_LINKS_REJECTED_LOCK_HELD",
      ~data=Some({"index": index}),
      (),
    )
  }
}

/* The publish gate refuses a tour whose scene has no room name, and its message
   used to send people to a "# button" that does not exist anywhere in the
   builder. The room is named here, from the scene row itself. */
let handleRenameRoom = (~canMutateProject: bool, ~dispatch, index, name: string) => {
  let trimmed = name->String.trim
  if canMutateProject && trimmed != "" {
    Logger.info(
      ~module_="SceneList",
      ~message="SCENE_ROOM_RENAMED",
      ~data=Some({"index": index}),
      (),
    )
    dispatch(Actions.ApplyLazyRename(index, trimmed))
  } else if !canMutateProject {
    Logger.warn(
      ~module_="SceneList",
      ~message="SCENE_ROOM_RENAME_REJECTED_LOCK_HELD",
      ~data=Some({"index": index}),
      (),
    )
  }
}

let handleDrop = (~canMutateProject: bool, ~dispatch, ~setDraggedIndex, targetIndex, e) => {
  JsxEvent.Mouse.preventDefault(e)
  setDraggedIndex(current => {
    switch current {
    | Some(fromIndex) =>
      if canMutateProject && fromIndex != targetIndex {
        Logger.info(
          ~module_="SceneList",
          ~message="SCENE_REORDER",
          ~data=Some({"from": fromIndex, "to": targetIndex}),
          (),
        )
        dispatch(Actions.ReorderScenes(fromIndex, targetIndex))
      }
      None
    | None => None
    }
  })
}
