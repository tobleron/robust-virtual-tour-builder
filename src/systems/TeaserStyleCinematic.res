open Types

let buildManifest = (state: state, ~skipAutoForward: bool, ~includeIntroPan: bool): result<
  motionManifest,
  string,
> => {
  let baseManifest = TeaserManifest.generateSimulationParityManifest(
    state,
    ~skipAutoForward,
    ~includeIntroPan,
  )
  let manifest = {
    ...baseManifest,
    shots: baseManifest.shots->Belt.Array.mapWithIndex((idx, shot) => {
      // The cinematic style trims the pre-pan wait between rooms, but the last
      // shot has no move of its own: trimming it there would leave the final
      // room visible only during the incoming crossfade. Keep its hold.
      if idx == 0 || idx == Belt.Array.length(baseManifest.shots) - 1 {
        shot
      } else {
        {...shot, waitBeforePanMs: 0}
      }
    }),
  }
  if Belt.Array.length(manifest.shots) == 0 {
    Error("No teaser shots available")
  } else {
    Ok(manifest)
  }
}
