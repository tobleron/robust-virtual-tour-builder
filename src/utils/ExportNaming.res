/* One source for the name an image gets inside an exported package.

   The image is uploaded under a name and the tour data inside the package
   points at a name. When those two are derived separately they drift - the
   archive holds "Scene 1.webp" while the manifest asks for "Scene 1" and
   "image.jpg" - and the export is refused for images that are, in fact, there.
   Both sides call this. */

let imageName = (~sceneName: string, ~fallback: string): string => {
  let base = UrlUtils.stripExtension(sceneName)
  let safeBase = if base == "" {
    fallback
  } else {
    base
  }
  safeBase ++ ".webp"
}
