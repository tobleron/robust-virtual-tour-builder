@react.component
let make = (~onOptionsChanged: SidebarBase.SidebarTypes.publishOptions => unit) => {
  let (includeWebPackage, setIncludeWebPackage) = React.useState(_ => true)
  let (includeStandalone2k, setIncludeStandalone2k) = React.useState(_ => false)
  let (includeLogo, setIncludeLogo) = React.useState(_ => true)
  let (includeMarketing, setIncludeMarketing) = React.useState(_ => true)

  // Publishing is refused while any scene has no room name
  // (ProjectConnectivity.validateTags). Say so here, before the button is
  // pressed, and say it in the tour's own terms: scene numbers, not the
  // uploaded file names, which is all the exporter can see.
  let scenes = AppContext.useSceneSlice().scenes
  let scenesWithoutRoom = scenes->Belt.Array.reduceWithIndex([], (acc, scene, index) => {
    let label = scene.label->String.trim
    let hasNoRoom = label == "" || String.toLowerCase(label) == "untagged"
    hasNoRoom ? Belt.Array.concat(acc, [Belt.Int.toString(index + 1)]) : acc
  })
  let roomCount = Belt.Array.length(scenesWithoutRoom)
  let roomList = scenesWithoutRoom->Array.joinUnsafe(", ")
  /* The first unnamed room by its row title, so the broker can find the row
     instead of hunting for "scene 2". */
  let firstUnnamedRow =
    scenes->Belt.Array.reduce("", (acc, scene) => {
      let label = scene.label->String.trim
      let hasNoRoom = label == "" || String.toLowerCase(label) == "untagged"
      if acc != "" || !hasNoRoom {
        acc
      } else {
        TourLogic.formatDisplayLabel(scene)
      }
    })

  let buildSelectedProfiles = (~includeWebPackageValue, ~includeStandalone2kValue) => {
    let acc = ref([])
    if includeWebPackageValue {
      acc := Belt.Array.concat(acc.contents, [#k4, #k2])
    }
    if includeStandalone2kValue {
      acc := Belt.Array.concat(acc.contents, [#standalone2k])
    }
    acc.contents
  }

  let emitOptions = (
    ~includeWebPackageValue=includeWebPackage,
    ~includeStandalone2kValue=includeStandalone2k,
    ~includeLogoValue=includeLogo,
    ~includeMarketingValue=includeMarketing,
    (),
  ) => {
    onOptionsChanged({
      selectedProfiles: buildSelectedProfiles(~includeWebPackageValue, ~includeStandalone2kValue),
      includeLogo: includeLogoValue,
      includeMarketing: includeMarketingValue,
    })
  }

  let optionLabel = (~label, ~meta="", ()) =>
    <span className="publish-options-row-copy">
      <span className="publish-options-row-title"> {React.string(label)} </span>
      {if meta != "" {
        <span className="publish-options-row-meta"> {React.string(meta)} </span>
      } else {
        React.null
      }}
    </span>

  <div className="publish-options-panel text-white">
    {if roomCount > 0 {
      <div className="publish-options-notice">
        <div className="publish-options-notice-title">
          {React.string(
            roomCount == 1
              ? "One scene still needs a room name"
              : Belt.Int.toString(roomCount) ++ " scenes still need a room name",
          )}
        </div>
        <div className="publish-options-notice-body">
          {React.string(
            (roomCount == 1 ? "Scene " : "Scenes ") ++
            roomList ++
            (roomCount == 1
              ? " has"
              : " have") ++
            " no room name yet, and the export stops there. " ++
            (firstUnnamedRow == ""
              ? ""
              : "Start with " ++ firstUnnamedRow ++ ", marked Needs a name in the scene list. ") ++
            "Name the room from the ⋯ menu on the scene's row - Name this room - then publish.",
          )}
        </div>
      </div>
    } else {
      React.null
    }}
    <div className="publish-options-section">
      <div className="publish-options-section-label"> {React.string("Package")} </div>
      <label className="publish-options-row">
        <input
          type_="checkbox"
          checked={includeWebPackage}
          onChange={_ =>
            setIncludeWebPackage(prev => {
              let next = !prev
              emitOptions(~includeWebPackageValue=next, ())
              next
            })}
          className="accent-orange-500"
        />
        {optionLabel(~label="Web Package", ~meta="4K default, 2K on small phones", ())}
      </label>
      <label className="publish-options-row">
        <input
          type_="checkbox"
          checked={includeStandalone2k}
          onChange={_ =>
            setIncludeStandalone2k(prev => {
              let next = !prev
              emitOptions(~includeStandalone2kValue=next, ())
              next
            })}
          className="accent-orange-500"
        />
        {optionLabel(
          ~label="Standalone HTML",
          ~meta="Single file, opens by double-click, no server needed",
          (),
        )}
      </label>
    </div>

    <div className="publish-options-divider" />

    <div className="publish-options-section">
      <div className="publish-options-section-label"> {React.string("Extras")} </div>
      <label className="publish-options-row">
        <input
          type_="checkbox"
          checked={includeLogo}
          onChange={_ =>
            setIncludeLogo(prev => {
              let next = !prev
              emitOptions(~includeLogoValue=next, ())
              next
            })}
          className="accent-orange-500"
        />
        {optionLabel(~label="Logo branding", ())}
      </label>
      <label className="publish-options-row">
        <input
          type_="checkbox"
          checked={includeMarketing}
          onChange={_ =>
            setIncludeMarketing(prev => {
              let next = !prev
              emitOptions(~includeMarketingValue=next, ())
              next
            })}
          className="accent-orange-500"
        />
        {optionLabel(~label="Marketing strip", ~meta="contact info", ())}
      </label>
    </div>
  </div>
}
