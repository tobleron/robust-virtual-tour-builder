open ReBindings

/* A package without the viewer engine opens blank, so a failed fetch has to
   stop the export rather than be logged and stepped over. The machine prefix
   keeps the detail in the log; ApiErrorMessage turns it into the sentence the
   user sees, which is to try again (a failed library fetch is usually a blip). */
let appendLibraries = async (
  ~formData: FormData.t,
  ~signal: option<BrowserBindings.AbortSignal.t>,
): result<unit, string> => {
  try {
    let panJSRes: result<Blob.t, string> = await ExporterUtils.fetchLib("pannellum.js", ~signal?)
    let isAborted = switch signal {
    | Some(s) => BrowserBindings.AbortSignal.aborted(s)
    | None => false
    }
    if isAborted {
      Ok()
    } else {
      let panCSSRes: result<Blob.t, string> = await ExporterUtils.fetchLib(
        "pannellum.css",
        ~signal?,
      )
      let isAborted2 = switch signal {
      | Some(s) => BrowserBindings.AbortSignal.aborted(s)
      | None => false
      }
      if isAborted2 {
        Ok()
      } else {
        switch (panJSRes, panCSSRes) {
        | (Ok(panJS), Ok(panCSS)) => {
            FormData.appendWithFilename(formData, "pannellum.js", panJS, "pannellum.js")
            FormData.appendWithFilename(formData, "pannellum.css", panCSS, "pannellum.css")
            Ok()
          }
        | (Error(e), _) | (_, Error(e)) =>
          Logger.error(~module_="Exporter", ~message="FETCH_LIBS_FAILED", ~data={"error": e}, ())
          Error("ViewerFilesUnavailable: " ++ e)
        }
      }
    }
  } catch {
  | exn =>
    let (msg, stack) = Logger.getErrorDetails(exn)
    Logger.error(
      ~module_="Exporter",
      ~message="FETCH_LIBS_FAILED",
      ~data={"error": msg, "stack": stack},
      (),
    )
    Error("ViewerFilesUnavailable: " ++ msg)
  }
}

