/* src/systems/ImageValidator.res */
open ReBindings

// Pure validation rules (size, type, dimensions).
let allowedExtensions = ["jpg", "jpeg", "png", "webp"]
let allowedMimeTypes = ["image/jpeg", "image/png", "image/webp"]

let getExtension = (name: string): string => {
  let parts = String.split(name, ".")
  let len = Array.length(parts)
  if len > 1 {
    switch Belt.Array.get(parts, len - 1) {
    | Some(e) => String.toLowerCase(e)
    | None => ""
    }
  } else {
    ""
  }
}

// A stitched 360 panorama (for example an Insta360 export) is equirectangular: width is twice the height.
// `tolerance` is the allowed relative deviation from 2:1 (0.05 = 5 percent).
let isEquirectangularRatio = (~width: int, ~height: int, ~tolerance: float=0.05): bool =>
  if width <= 0 || height <= 0 {
    false
  } else {
    let ratio = Int.toFloat(width) /. Int.toFloat(height)
    Math.abs(ratio -. 2.0) /. 2.0 <= tolerance
  }

let isSupportedImageType = (~mime: string, ~ext: string): bool => {
  let normalizedMime = String.toLowerCase(mime)
  if normalizedMime == "" {
    Array.includes(allowedExtensions, ext)
  } else {
    Array.includes(allowedMimeTypes, normalizedMime)
  }
}

let validateFiles = (files: array<File.t>, onInvalid: string => unit) => {
  Belt.Array.keep(files, f => {
    let name = File.name(f)
    let ext = getExtension(name)
    let isImage = isSupportedImageType(~mime=File.type_(f), ~ext)

    if !isImage {
      onInvalid(name)
    }
    isImage
  })
}

let validateFilesAsync = (
  files: array<File.t>,
  onInvalid: string => unit,
  ~signal: option<BrowserBindings.AbortSignal.t>=?,
): Promise.t<array<File.t>> => {
  let tasks = files->Belt.Array.map(file =>
    WorkerPool.validateImageWithWorker(
      file,
      ~timeoutMs=Constants.Media.uploadValidateWorkerTimeoutMs,
      ~signal?,
    )->Promise.then(workerDecision =>
      switch workerDecision {
      | Some(isImage) => Promise.resolve((file, isImage))
      | None =>
        Logger.warn(
          ~module_="ImageValidator",
          ~message="VALIDATE_IMAGE_WORKER_FALLBACK",
          ~data=Some({"filename": File.name(file)}),
          (),
        )
        // Fallback to existing local validation when worker is unavailable/fails.
        let name = File.name(file)
        let ext = getExtension(name)
        let isImage = isSupportedImageType(~mime=File.type_(file), ~ext)
        Promise.resolve((file, isImage))
      }
    )
  )

  Promise.all(tasks)->Promise.then(results => {
    Promise.resolve(
      results->Belt.Array.keepMap(((file, isImage)) => {
        if isImage {
          Some(file)
        } else {
          onInvalid(File.name(file))
          None
        }
      }),
    )
  })
}
