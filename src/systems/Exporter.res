/* src/systems/Exporter.res */
open ReBindings
open Types

/* --- Main Logic --- */
/* --- Duplicate image names --- */

/* The names more than one room would take inside a package.

   A package names each room's image after the room, so two rooms resolving to
   one name would share an image: one room shows the other's picture, or one
   overwrites the other. Refusing, with the rooms named, is better than shipping
   a tour that shows the wrong room.

   Exported so the refusal is tested where it lives. Room names are derived from
   "<sequence>_<label>.webp" as a tour is loaded, so the normal flow cannot
   produce a collision, and a browser spec that has to construct one is testing a
   door the product does not have.

   One entry per room, keyed by identity: a scene that somehow appears twice in
   the export list must not look like two rooms sharing a name. */
let duplicateImageNames = (rooms: array<scene>): array<string> => {
  let roomsById =
    rooms->Belt.Array.reduce(Belt.Map.String.empty, (acc, scene) =>
      acc->Belt.Map.String.set(scene.id, scene.name)
    )
  let counts = roomsById->Belt.Map.String.reduce(Belt.Map.String.empty, (acc, _id, name) => {
    let imageName = ExportNaming.imageName(~sceneName=name, ~fallback=_id)
    acc->Belt.Map.String.update(imageName, existing => Some(existing->Option.getOr(0) + 1))
  })
  rooms
  ->Belt.Array.keepMap(scene => {
    let imageName = ExportNaming.imageName(~sceneName=scene.name, ~fallback=scene.id)
    switch counts->Belt.Map.String.get(imageName) {
    | Some(count) if count > 1 => Some(scene.name->String.trim)
    | _ => None
    }
  })
  ->Belt.Set.String.fromArray
  ->Belt.Set.String.toArray
}

let exportTour = async (
  scenes: array<scene>,
  ~tourName: string,
  ~logo: option<file>,
  ~includeLogo: bool=true,
  ~projectData: option<JSON.t>=?,
  ~signal: BrowserBindings.AbortSignal.t,
  onProgress: option<(float, float, string) => unit>,
  ~opId: option<OperationLifecycle.operationId>=?,
  publishProfiles: array<string>,
): result<unit, string> => {
  /* A room with no floor is a room on the ground floor, not a room to leave out.
     This used to keep only scenes with a non-empty floor, so a tour whose scenes
     had none exported as a package with no rooms at all - silently, since the
     package still opens. Every scene is exported now, and a missing floor is
     read as ground. */
  let exportScenes = scenes->Belt.Array.map(s =>
    if s.floor->String.trim == "" {
      {...s, floor: "ground"}
    } else {
      s
    }
  )
  Logger.warn(
    ~module_="Exporter",
    ~message="EXPORT_ENTRY",
    ~data=Some({
      "scenes": Int.toString(Belt.Array.length(scenes)),
      "exportScenes": Int.toString(Belt.Array.length(exportScenes)),
      "tourName": tourName,
    }),
    (),
  )
  let scenesWithoutFloor =
    scenes->Belt.Array.reduce(0, (acc, s) => s.floor->String.trim == "" ? acc + 1 : acc)
  if scenesWithoutFloor > 0 {
    Logger.warn(
      ~module_="Exporter",
      ~message="EXPORT_SCENES_DEFAULTED_TO_GROUND_FLOOR",
      ~data=Some({
        "scenes": Int.toString(scenesWithoutFloor),
        "total": Int.toString(Belt.Array.length(scenes)),
      }),
      (),
    )
  }

  let opId = ExporterRuntime.resolveOpId(~opId, ~sceneCount=Belt.Array.length(scenes), ~tourName)

  let currentPhase = ref("INITIAL")
  let logoPhaseStart = 3.0
  let logoPhaseEnd = 7.0

  let progress = (p, t, m) => {
    ExporterRuntime.reportProgress(~opId, ~currentPhase, ~onProgress, p, t, m)
  }

  let reportLogoPhaseProgress = (~fraction: float, ~message: string) => {
    let clampedFraction = if fraction < 0.0 {
      0.0
    } else if fraction > 1.0 {
      1.0
    } else {
      fraction
    }
    progress(logoPhaseStart +. (logoPhaseEnd -. logoPhaseStart) *. clampedFraction, 100.0, message)
  }

  let tourName = if tourName == "" {
    ExporterRuntime.normalizeTourName(tourName)
  } else {
    tourName
  }
  let safeName = tourName->String.replaceRegExp(/[^a-z0-9]/gi, "_")->String.toLowerCase

  progress(0.0, 100.0, "Preparing export...")
  let exportStartTime = Date.now()

  Logger.startOperation(
    ~module_="Exporter",
    ~operation="EXPORT",
    ~data=Some({
      "sceneCount": Belt.Array.length(exportScenes),
      "originalSceneCount": Belt.Array.length(scenes),
      "tourName": tourName,
    }),
    (),
  )

  try {
    if Belt.Array.length(exportScenes) == 0 {
      let msg = "No scenes have a floor set. Assign floors first."
      Logger.warn(
        ~module_="Exporter",
        ~message="EXPORT_BLOCKED_NO_FLOOR_SCENES",
        ~data=Some({"originalSceneCount": Belt.Array.length(scenes)}),
        (),
      )
      JsError.throwWithMessage(msg)
    }

    /* 0. Project Validation: Connectivity and Tags */
    switch ProjectConnectivity.validateProjectForGeneration(exportScenes) {
    | Ok() => ()
    | Error({message, scenes, count}) =>
      Logger.warn(
        ~module_="Exporter",
        ~message="EXPORT_BLOCKED_VALIDATION_FAILED",
        ~data=Some({"count": count, "scenes": scenes}),
        (),
      )
      JsError.throwWithMessage("Export blocked: " ++ message)
    }

    /* A package names each room's image after the room. Two rooms with the same
       name therefore get the same image name: one image for two rooms, or one
       overwriting the other. Refusing, with the rooms named, is better than
       shipping a tour that shows the wrong room. */
    let duplicateRoomNames = duplicateImageNames(exportScenes)
    switch Belt.Array.length(duplicateRoomNames) {
    | 0 => ()
    | _ =>
      let names = duplicateRoomNames
      let listed = names->Array.joinUnsafe(", ")
      Logger.warn(
        ~module_="Exporter",
        ~message="EXPORT_BLOCKED_DUPLICATE_ROOM_NAMES",
        ~data=Some({"rooms": listed}),
        (),
      )
      JsError.throwWithMessage(
        "Export blocked: these rooms would share one image in the package - " ++
        listed ++ ". A package names each room's image after the room, so one image would stand for both. Rename one of them and export again.",
      )
    }

    currentPhase := "HEALTH_CHECK"
    progress(1.0, 100.0, "Verifying connection...")
    if !NetworkStatus.isOnline() {
      let msg = "NetworkOffline: " ++ ExporterUtils.backendOfflineExportMessage()
      JsError.throwWithMessage(msg)
    }
    let backendHealthy = await Resizer.checkBackendHealth()
    if !backendHealthy {
      let msg = ExporterUtils.backendOfflineExportMessage()
      Logger.warn(
        ~module_="Exporter",
        ~message="EXPORT_BACKEND_UNREACHABLE_PRECHECK",
        ~data=Some({"backendUrl": Constants.backendUrl}),
        (),
      )
      JsError.throwWithMessage(msg)
    }

    let formData = FormData.newFormData()
    let version = Version.version
    let token = Dom.Storage2.localStorage->Dom.Storage2.getItem("auth_token")
    let finalToken = switch token {
    | Some(t) => Some(t)
    | None if Constants.isDebugBuild() => Some("dev-token")
    | None => None
    }

    /* 1. Set Logo (prioritize custom uploaded logo) */
    currentPhase := "LOGO"
    reportLogoPhaseProgress(~fraction=0.0, ~message="Packaging logo...")
    Logger.debug(~module_="Exporter", ~message="PHASE_LOGO", ())

    let logoFilename = await ExporterPackaging.appendLogo(
      ~formData,
      ~logo,
      ~allowDefaultLogoFallback=includeLogo,
      ~authToken=finalToken,
      ~signal=Some(signal),
      ~reportProgress=reportLogoPhaseProgress,
    )

    /* 2. Generate HTML Templates */
    currentPhase := "TEMPLATES"
    progress(logoPhaseEnd, 100.0, "Generating tour pages...")
    Logger.debug(~module_="Exporter", ~message="PHASE_TEMPLATES", ())
    ExporterPackaging.appendTemplates(
      ~formData,
      ~exportScenes,
      ~tourName,
      ~logoFilename,
      ~version,
      ~projectData?,
      ~publishProfiles,
    )

    /* 3. Append Libraries */
    currentPhase := "LIBRARIES"
    progress(12.0, 100.0, "Bundling viewer engine...")
    Logger.debug(~module_="Exporter", ~message="PHASE_LIBRARIES", ())
    switch await ExporterPackaging.appendLibraries(~formData, ~signal=Some(signal)) {
    | Ok() => ()
    | Error(msg) => JsError.throwWithMessage(msg)
    }

    /* 4. Append Scene Images */
    currentPhase := "SCENES"
    let totalScenes = Belt.Array.length(exportScenes)
    progress(15.0, 100.0, "Packaging scenes...")
    Logger.debug(
      ~module_="Exporter",
      ~message="PHASE_SCENES",
      ~data=Some({"count": totalScenes}),
      (),
    )
    switch await ExporterPackaging.appendScenes(
      ~formData,
      ~exportScenes,
      ~authToken=finalToken,
      ~progress,
      ~signal=Some(signal),
    ) {
    | Ok() => ()
    | Error(msg) => JsError.throwWithMessage(msg)
    }

    /* 5. Send via XHR */
    currentPhase := "UPLOAD"
    progress(40.0, 100.0, "Starting upload...")
    Logger.info(~module_="Exporter", ~message="UPLOAD_START", ())
    let backendUrl = Constants.backendUrl
    let zipBlob = await ExporterRuntime.uploadWithRetry(
      ~formData,
      ~progress,
      ~backendUrl,
      ~totalScenes,
      ~signal,
      ~opId,
      ~token=finalToken,
      ~retryCount=0,
    )

    progress(100.0, 100.0, "Export complete")
    /* Two packages from the same tour used to share one file name, so after
       downloading both nobody could tell which was which. The name now says
       what is inside: a web package is hosted, a standalone package is one
       file you hand over. */
    let hasWebPackage =
      publishProfiles->Belt.Array.some(profile => !String.startsWith(profile, "desktop_blob_"))
    let hasStandalonePackage =
      publishProfiles->Belt.Array.some(profile => String.startsWith(profile, "desktop_blob_"))
    let modeSuffix = switch (hasWebPackage, hasStandalonePackage) {
    | (true, true) => "_web_standalone"
    | (true, false) => "_web"
    | (false, true) => "_standalone"
    | (false, false) => ""
    }
    let filename = `Export_RMX_${safeName}_v${version}${modeSuffix}.zip`
    OperationLifecycle.complete(opId, ~result=filename, ())
    Logger.endOperation(
      ~module_="Exporter",
      ~operation="EXPORT",
      ~data=Some({"filename": filename, "durationMs": Date.now() -. exportStartTime}),
      (),
    )
    Logger.info(
      ~module_="Exporter",
      ~message="DOWNLOAD_TRIGGERED",
      ~data=Some({"filename": filename}),
      (),
    )
    DownloadSystem.saveBlob(zipBlob, filename)
    Ok()
  } catch {
  | exn => {
      let (msgFromLogger, stack) = Logger.getErrorDetails(exn)
      let msg = ExporterUtils.normalizeThrowableMessage(exn)
      let normalizedStack = if stack != "" {
        stack
      } else {
        msgFromLogger
      }

      if String.includes(msg, "AbortError") {
        Logger.info(~module_="Exporter", ~message="EXPORT_CANCELLED", ())
        OperationLifecycle.cancel(opId)
        progress(0.0, 0.0, "Cancelled")
        Error("CANCELLED")
      } else {
        /* A failed publish used to show whatever came back: a JSON envelope, an
           HTML error page or the bytes of a dead upload. The reason stays in the
           log; the user gets one sentence they can act on. */
        let finalMsg = ApiErrorMessage.toUserMessage(msg)

        Logger.error(
          ~module_="Exporter",
          ~message="EXPORT_FAILED",
          ~data={"error": finalMsg, "stack": normalizedStack, "phase": currentPhase.contents},
          (),
        )
        OperationLifecycle.fail(opId, finalMsg)
        progress(0.0, 0.0, "Failed")
        Error(finalMsg)
      }
    }
  }
}
