/* src/systems/ProjectSystem.res - Consolidated Project System */
open ReBindings
open Types

type onProgress = (int, int, string) => unit
type apiError = string

let projectFromState = (state: state): Types.project => {
  {
    tourName: state.tourName,
    inventory: state.inventory,
    sceneOrder: state.sceneOrder,
    lastUsedCategory: state.lastUsedCategory,
    exifReport: state.exifReport,
    sessionId: state.sessionId,
    timeline: state.timeline,
    logo: state.logo,
    marketingComment: state.marketingComment,
    marketingPhone1: state.marketingPhone1,
    marketingPhone2: state.marketingPhone2,
    marketingForRent: state.marketingForRent,
    marketingForSale: state.marketingForSale,
    tripodDeadZoneEnabled: state.tripodDeadZoneEnabled,
    nextSceneSequenceId: state.nextSceneSequenceId,
  }
}

let encodeProjectFromState = (state: state): JSON.t => {
  JsonParsers.Encoders.project(projectFromState(state))
}

/* The package carries one webp per scene, named after the scene. The tour data
   inside the package has to point at that same name, or the archive and its
   manifest disagree and the export is refused for images that are there. The
   name comes from ExportNaming, the same function the uploader uses. */
let projectForExport = (state: state): Types.project => {
  let withExportFiles = (scene: Types.scene): Types.scene => {
    let name = ExportNaming.imageName(~sceneName=scene.name, ~fallback=scene.id)
    {
      ...scene,
      file: Url(name),
      tinyFile: Some(Url(name)),
      originalFile: Some(Url(name)),
    }
  }
  let inventory =
    state.inventory->Belt.Map.String.map(entry =>
      switch entry.status {
      | Active => {...entry, scene: withExportFiles(entry.scene)}
      | Deleted(_) => entry
      }
    )
  {...projectFromState(state), inventory}
}

let encodeProjectForExport = (state: state): JSON.t =>
  JsonParsers.Encoders.project(projectForExport(state))

/* --- Validator --- */

let validationReportWrapperDecoder = JsonCombinators.Json.Decode.object(field => {
  field.required("validationReport", JsonParsers.Shared.validationReport)
})

let validateProjectStructure = (data: JSON.t): result<JSON.t, apiError> =>
  ProjectSystemLoad.validateProjectStructure(data)

let notifyProjectValidationWarnings = (report: SharedTypes.validationReport) =>
  ProjectSystemLoad.notifyProjectValidationWarnings(report)

let verifyProjectLoadPolicy = (projectData: JSON.t): result<
  option<SharedTypes.validationReport>,
  apiError,
> => ProjectSystemLoad.verifyProjectLoadPolicy(projectData, ~validationReportWrapperDecoder)

let mergeValidationReport: (
  JSON.t,
  JSON.t,
) => JSON.t = %raw(`(projectJson, validationReport) => ({...projectJson, validationReport})`)

let encodeValidationReport = (report: SharedTypes.validationReport): JSON.t =>
  ProjectSystemLoad.encodeValidationReport(report)

/* --- Loader --- */

let processLoadedProjectData = (
  resultSessionData: result<(string, JSON.t), apiError>,
  ~loadStartTime: float,
  ~onProgress: option<onProgress>=?,
): Promise.t<BackendApi.apiResult<(string, JSON.t)>> => {
  ProjectSystemLoad.processLoadedProjectData(
    resultSessionData,
    ~loadStartTime,
    ~onProgress?,
    ~verifyProjectLoadPolicy,
    ~notifyProjectValidationWarnings,
    ~mergeValidationReport,
    ~encodeValidationReport,
  )
}

/* A project can arrive with scenes that no hotspot points at - a tour exported
   from another tool, or one whose links have not been drawn yet. Those scenes
   are kept now, and this is how the user hears about them instead of finding
   out from a scene list that looks short. */
/* What an imported package has to say about itself, said once.
   The server validates the package and returns what it found in
   project_data.validationReport - "Scene 'Room 2': Image file not found in ZIP"
   among them. Nothing on this side read that report after an import, so a room
   whose photo never arrived opened blank with no word to the person.

   It is one message, not one per warning: a two-room package with a missing
   photo used to raise four toasts, two of which repeated each other and one of
   which was about a room nobody had asked about. The count leads, the first
   thing that is wrong is named, and the full list is on the notification's
   details for whoever wants it. */
let notifyProjectReport = (projectData: JSON.t) => {
  let decoder = JsonCombinators.Json.Decode.object(field =>
    field.required("validationReport", JsonParsers.Shared.validationReport)
  )
  switch JsonCombinators.Json.decode(projectData, decoder) {
  | Ok(report) =>
    let photoWarnings = report.warnings->Belt.Array.keep(w =>
      String.includes(w, "Image file not found")
    )
    let orphanCount = Array.length(report.orphanedScenes)
    let otherWarnings = Array.length(report.warnings) - Array.length(photoWarnings)

    let parts = []
    if Array.length(photoWarnings) > 0 {
      parts->Belt.Array.push(
        Array.length(photoWarnings) == 1
          ? "1 room in this package has no image, so it will open blank. The room was kept."
          : Int.toString(Array.length(photoWarnings)) ++
            " rooms in this package have no image, so they will open blank. They were kept.",
      )
    }
    if orphanCount > 0 {
      parts->Belt.Array.push(
        orphanCount == 1
          ? "1 room is not linked from another room yet, so it is only reachable by name."
          : Int.toString(orphanCount) ++
            " rooms are not linked from another room yet, so they are only reachable by name.",
      )
    }
    if Array.length(photoWarnings) == 0 && otherWarnings > 0 {
      parts->Belt.Array.push(
        otherWarnings == 1
          ? "1 warning while opening this package."
          : Int.toString(otherWarnings) ++ " warnings while opening this package.",
      )
    }

    if Array.length(parts) > 0 {
      let details = Array.length(report.warnings) > 0
        ? Some(report.warnings->Belt.Array.joinWith("\n", w => w))
        : None
      NotificationManager.dispatch({
        id: "",
        importance: Warning,
        context: Operation("project_import"),
        message: parts->Belt.Array.joinWith(" ", p => p),
        details,
        action: None,
        /* Ten seconds, not the five a generic warning gets: this names a room
           the person has to go and fix, and five is not long enough to read it
           and decide what to do. */
        duration: 10000,
        dismissible: true,
        createdAt: Date.now(),
      })
    }
  | Error(_) => ()
  }
}

let loadProjectZip = (
  zipFile: File.t,
  ~signal: option<BrowserBindings.AbortSignal.t>=?,
  ~onProgress: option<onProgress>=?,
  ~opId: option<OperationLifecycle.operationId>=?,
) => {
  let ownsLifecycle = opId->Option.isNone
  let opId = switch opId {
  | Some(id) => id
  | None =>
    OperationLifecycle.start(
      ~type_=ProjectLoad,
      ~scope=Blocking,
      ~phase="Project Load",
      ~meta=Logger.castToJson({"filename": File.name(zipFile), "size": File.size(zipFile)}),
      (),
    )
  }

  let progress = (curr, total, msg, ~phase: option<string>=?) => {
    let pct = if total > 0 {
      Float.fromInt(curr) /. Float.fromInt(total) *. 100.0
    } else {
      0.0
    }
    let phaseName = phase->Option.getOr("Project Load")
    OperationLifecycle.progress(opId, pct, ~message=msg, ~phase=phaseName, ())
    switch onProgress {
    | Some(cb) => cb(curr, total, msg)
    | None => ()
    }
  }

  progress(0, 100, "Uploading project...", ~phase="Project Load")
  let loadStartTime = Date.now()
  Logger.startOperation(
    ~module_="ProjectManager",
    ~operation="PROJECT_LOAD",
    ~data=Some({"filename": File.name(zipFile), "size": File.size(zipFile)}),
    (),
  )

  BackendApi.importProject(zipFile, ~signal?, ~operationId=opId)
  ->Promise.then(resultRes => {
    switch resultRes {
    | Ok(response) =>
      /* The version this import created, so the tab knows which copy it is
         editing before it writes its first draft. Without it the first save had
         no base to send and any draft written meanwhile carried none. */
      if response.updatedAt != "" {
        ServerVersion.record(~sessionId=response.sessionId, ~updatedAt=response.updatedAt)
      }
      OperationLifecycle.progress(
        opId,
        50.0,
        ~message="Processing response...",
        ~phase="Project Load",
        (),
      )
      progress(50, 100, "Processing response...", ~phase="Project Load")
      validateProjectStructure(response.projectData)
      ->Belt.Result.map(pd => (response.sessionId, pd))
      ->Promise.resolve
    | Error(msg) => Promise.resolve(Error(msg))
    }
  })
  ->Promise.then(resultSessionData =>
    processLoadedProjectData(resultSessionData, ~loadStartTime, ~onProgress=(curr, total, msg) =>
      progress(curr, total, msg)
    )
  )
  ->Promise.then(result => {
    if ownsLifecycle {
      switch result {
      | Ok(_) => OperationLifecycle.complete(opId, ~result="Success", ())
      | Error(msg) => OperationLifecycle.fail(opId, msg)
      }
    }
    Promise.resolve(result)
  })
  ->Promise.catch(err => {
    let (msg, _) = Logger.getErrorDetails(err)
    if ownsLifecycle {
      OperationLifecycle.fail(opId, msg)
    }
    Promise.resolve(Error(msg))
  })
}

/* --- Saver --- */

let createSavePackage = (
  state: state,
  ~signal=?,
  ~onProgress: option<onProgress>=?,
  ~opId: option<OperationLifecycle.operationId>=?,
): Promise.t<result<Blob.t, apiError>> => {
  ProjectSystemSave.createSavePackage(
    state,
    ~encodeProjectFromState,
    ~signal?,
    ~onProgress?,
    ~opId?,
  )
}
