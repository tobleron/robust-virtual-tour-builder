// @efficiency-role: ui-component

/* A tour can outlive the panorama file it points at: the project still has the
   room, its hotspots and its place in the tour, but the image behind it is gone.
   Pannellum fails silently there and leaves a black stage with a console error.
   This overlay says what happened, in the tour's own terms, and leaves the room
   and the navigation around it usable. */

@react.component
let make = (~scene: option<Types.scene>) => {
  let (missing, setMissing) = React.useState(() => false)

  let url = switch scene {
  | Some(s) => Types.fileToUrl(s.file)
  | None => ""
  }

  let roomName = switch scene {
  | Some(s) =>
    let label = s.label->String.trim
    if label == "" {
      "This scene"
    } else {
      "\u{201C}" ++ label ++ "\u{201D}"
    }
  | None => "This scene"
  }

  /* A new scene starts clean: the previous scene's failure says nothing about
     this one. */
  React.useEffect1(() => {
    setMissing(_ => false)
    None
  }, [url])

  switch (scene, missing) {
  | (Some(_), true) =>
    <div
      dataTestId="viewer-image-missing"
      ariaLive=#polite
      className="absolute inset-0 z-[12000] flex items-center justify-center bg-slate-900/85 backdrop-blur-sm"
    >
      <div
        className="max-w-sm mx-4 rounded-xl border border-white/15 bg-slate-800/95 px-5 py-4 text-center shadow-xl"
      >
        <h3 className="text-white text-sm font-semibold tracking-tight">
          {React.string("The image for this scene is missing")}
        </h3>
        <p className="mt-2 text-[12px] leading-relaxed text-slate-300">
          {React.string(
            roomName ++
            " points at a panorama that is no longer in this tour's files. The room, its links and the rest of the tour are untouched.",
          )}
        </p>
        <p className="mt-2 text-[12px] leading-relaxed text-slate-400">
          {React.string(
            "To bring it back, remove this scene from the list and import the panorama again.",
          )}
        </p>
      </div>
    </div>
  | (Some(_), false) =>
    <img
      src={url}
      alt=""
      ariaHidden=true
      className="hidden"
      dataTestId="viewer-image-probe"
      onError={_ => {
        ViewerMissingImages.mark(url)
        setMissing(_ => true)
      }}
      onLoad={_ => ViewerMissingImages.clear(url)}
    />
  | (None, _) => React.null
  }
}
