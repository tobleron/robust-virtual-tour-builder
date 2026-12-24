/* src/systems/Api/ProjectImportOrchestrator.res */

open ApiHelpers
open ReBindings
include ProjectImportApi

/* A chunk request that never settles leaves the import hanging with no message,
   which is the worst way for this to fail: the user waits and nothing says why.
   The timer turns a stalled request into an ordinary error the caller can show. */
let withTimeout = (
  promise: Promise.t<result<'a, string>>,
  ~ms: int,
  ~onTimeout: string,
): Promise.t<result<'a, string>> =>
  Promise.race([
    promise,
    Promise.make((resolve, _reject) => {
      let _ = ReBindings.Window.setTimeout(() => resolve(Error(onTimeout)), ms)
    }),
  ])

let chunkTimeoutMs = 60000

let notifyImportStopped = (reason: string) =>
  NotificationManager.dispatch({
    id: "",
    importance: Error,
    context: Operation("project_import"),
    message: "Import stopped: " ++ reason ++ " The tour was not imported.",
    details: None,
    action: None,
    duration: NotificationTypes.defaultTimeoutMs(Error),
    dismissible: true,
    createdAt: Date.now(),
  })

let rec uploadMissingChunks = async (
  file: File.t,
  ~uploadId: string,
  ~chunkSizeBytes: int,
  ~totalChunks: int,
  ~receivedChunks: array<int>,
  ~currentIndex: int,
  ~signal: option<BrowserBindings.AbortSignal.t>=?,
  ~operationId: option<string>=?,
): apiResult<unit> => {
  if currentIndex >= totalChunks {
    Ok()
  } else if receivedChunks->Belt.Array.some(idx => idx == currentIndex) {
    await uploadMissingChunks(
      file,
      ~uploadId,
      ~chunkSizeBytes,
      ~totalChunks,
      ~receivedChunks,
      ~currentIndex=currentIndex + 1,
      ~signal?,
      ~operationId?,
    )
  } else {
    let chunkResult = await withTimeout(
      requestImportChunk(
        file,
        ~uploadId,
        ~chunkIndex=currentIndex,
        ~chunkSizeBytes,
        ~signal?,
        ~operationId?,
      ),
      ~ms=chunkTimeoutMs,
      ~onTimeout="the server stopped answering while the package was uploading. Try the import again.",
    )
    switch chunkResult {
    | Ok(_) =>
      await uploadMissingChunks(
        file,
        ~uploadId,
        ~chunkSizeBytes,
        ~totalChunks,
        ~receivedChunks,
        ~currentIndex=currentIndex + 1,
        ~signal?,
        ~operationId?,
      )
    | Error(msg) => Error(msg)
    }
  }
}

let importProject = (
  file: File.t,
  ~signal: option<BrowserBindings.AbortSignal.t>=?,
  ~operationId: option<string>=?,
): Promise.t<apiResult<importResponse>> => {
  RequestQueue.schedule(() => {
    let chunkedFlow = async () => {
      let initResult = await requestImportInit(file, ~signal?, ~operationId?)
      switch initResult {
      | Error(msg) => Error(msg)
      | Ok(initData) =>
        let statusResult = await requestImportStatus(initData.uploadId, ~signal?, ~operationId?)
        let receivedChunks = switch statusResult {
        | Ok(status) => status.receivedChunks
        | Error(msg) =>
          Logger.warn(
            ~module_="ProjectImportOrchestrator",
            ~message="CHUNK_IMPORT_STATUS_FALLBACK_EMPTY",
            ~data=Logger.castToJson({"reason": msg, "uploadId": initData.uploadId}),
            (),
          )
          []
        }

        let uploadResult = await uploadMissingChunks(
          file,
          ~uploadId=initData.uploadId,
          ~chunkSizeBytes=initData.chunkSizeBytes,
          ~totalChunks=initData.totalChunks,
          ~receivedChunks,
          ~currentIndex=0,
          ~signal?,
          ~operationId?,
        )

        switch uploadResult {
        | Error(msg) =>
          notifyImportStopped(msg)
          Logger.error(
            ~module_="ProjectImportOrchestrator",
            ~message="IMPORT_ABORT_START",
            ~data=Logger.castToJson({"uploadId": initData.uploadId, "reason": msg}),
            (),
          )
          let _ = await requestImportAbort(initData.uploadId, ~signal?, ~operationId?)
          Error(msg)
        | Ok(_) =>
          await requestImportComplete(
            file,
            ~uploadId=initData.uploadId,
            ~totalChunks=initData.totalChunks,
            ~signal?,
            ~operationId?,
          )
        }
      }
    }

    chunkedFlow()->Promise.catch(e =>
      ApiHelpers.handleError(
        ~module_="ProjectImportOrchestrator",
        e,
        "Project import failed",
        "IMPORT_ERROR",
      )
    )
  })
}
