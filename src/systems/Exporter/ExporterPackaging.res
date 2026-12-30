open ReBindings
open Types

type optimizedAsset = ExporterPackagingAssets.optimizedAsset = {blob: Blob.t, filename: string}
type marketingBannerPayload = ExporterPackagingTemplates.marketingBannerPayload = {
  showRent: bool,
  showSale: bool,
  body: string,
  phone1: string,
  phone2: string,
}

let normalizeMarketingValue = (value: string): string =>
  ExporterPackagingTemplates.normalizeMarketingValue(value)

let toWebpFilename = (name: string, ~fallback: string): string => {
  ExporterPackagingAssets.toWebpFilename(name, ~fallback)
}

let optimizeBlobAsWebp = async (
  ~blob: Blob.t,
  ~filenameHint: string,
  ~quality: float,
  ~maxWidth: float,
  ~maxHeight: float,
): result<optimizedAsset, string> =>
  await ExporterPackagingAssets.optimizeBlobAsWebp(
    ~blob,
    ~filenameHint,
    ~quality,
    ~maxWidth,
    ~maxHeight,
  )

let appendLogo = async (
  ~formData: FormData.t,
  ~logo: option<file>,
  ~allowDefaultLogoFallback: bool=true,
  ~authToken: option<string>,
  ~signal: option<BrowserBindings.AbortSignal.t>,
  ~reportProgress: (~fraction: float, ~message: string) => unit,
): option<string> =>
  await ExporterPackagingAssets.appendLogo(
    ~formData,
    ~logo,
    ~allowDefaultLogoFallback,
    ~authToken,
    ~signal,
    ~reportProgress,
  )

let appendTemplates = (
  ~formData: FormData.t,
  ~exportScenes: array<scene>,
  ~tourName: string,
  ~logoFilename: option<string>,
  ~version: string,
  ~projectData: option<JSON.t>=?,
  ~publishProfiles: array<string>,
): unit =>
  ExporterPackagingTemplates.appendTemplates(
    ~formData,
    ~exportScenes,
    ~tourName,
    ~logoFilename,
    ~version,
    ~projectData?,
    ~publishProfiles,
  )

let appendLibraries = async (
  ~formData: FormData.t,
  ~signal: option<BrowserBindings.AbortSignal.t>,
): result<unit, string> => await ExporterPackagingSceneAssets.appendLibraries(~formData, ~signal)

let appendScenes = async (
  ~formData: FormData.t,
  ~exportScenes: array<scene>,
  ~authToken: option<string>,
  ~progress: (float, float, string) => unit,
  ~signal: option<BrowserBindings.AbortSignal.t>,
): result<unit, string> => {
  let totalScenes = Belt.Array.length(exportScenes)

  let rec appendScenesList = async (sceneList, idx, ~signal) => {
    let isAborted = switch signal {
    | Some(s) => BrowserBindings.AbortSignal.aborted(s)
    | None => false
    }
    if isAborted {
      Error("AbortError: Export cancelled by user")
    } else {
      switch sceneList {
      | list{} => Ok()
      | list{s, ...rest} => {
          /* An empty original is not an original. A scene restored from a
             saved project can carry originalFile: Url(""), and preferring it
             meant fetching "" - which the dev server answers with index.html
             and a 200, so the export decoded an HTML page and reported "the
             source image could not be decoded". The empty one is skipped and
             the scene's own file is used. */
          let hasImage = f =>
            switch f {
            | Blob(_) | File(_) => true
            | Url(u) => u != ""
            }
          let sourceFile = switch s.originalFile {
          | Some(f) if hasImage(f) => f
          | _ => s.file
          }

          let _ = %raw(`(function (o, hint) {
            try {
              var w = window;
              var h = w.__VTB_EXPORT_ASSETS__ || (w.__VTB_EXPORT_ASSETS__ = []);
              var tag = 'none';
              var u = '';
              if (o) { if (o.TAG !== undefined) { tag = o.TAG; } else { tag = 'obj'; } }
              if (o && o._0 && typeof o._0 === 'string') { u = o._0.slice(0, 120); }
              var dump = '';
              try { dump = JSON.stringify(o).slice(0, 200); } catch (e2) { dump = 'unserializable'; }
              h.push({kind: 'source', name: hint, tag: tag, url: u, dump: dump});
              if (h.length > 50) h.shift();
            } catch (e) {}
            return 0;
          })`)(sourceFile, s.name)
          let blobResult = switch sourceFile {
          | Blob(b) => Ok(b)
          | File(f) => Ok(UiHelpers.fileToBlob(File(f)))
          | Url("") =>
            Error(
              "Scene '" ++ s.name ++
              "' has no image: the project holds no file for this scene. Re-import the panorama.",
            )
          | Url(url) =>
            let initial = await ExporterUtils.fetchSceneUrlBlob(~url, ~authToken, ~signal?)
            switch initial {
            | Ok(_) => initial
            | Error(msg) =>
              let usingDevToken = switch authToken {
              | Some(t) => t == "dev-token"
              | None => false
              }
              if (
                Constants.isDebugBuild() &&
                !usingDevToken &&
                ExporterUtils.isUnauthorizedHttpError(msg)
              ) {
                await ExporterUtils.fetchSceneUrlBlob(~url, ~authToken=Some("dev-token"), ~signal?)
              } else {
                initial
              }
            }
          }

          switch blobResult {
          | Ok(fileBlob) =>
            let _ = %raw(`(function (b, hint) {
              try {
                var w = window;
                var h = w.__VTB_EXPORT_ASSETS__ || (w.__VTB_EXPORT_ASSETS__ = []);
                h.push({kind: 'blob', name: hint, type: (b && b.type) || '', size: (b && b.size) || 0});
                if (h.length > 50) h.shift();
              } catch (e) {}
              return 0;
            })`)(fileBlob, s.name)
            switch await ExporterPackagingAssets.optimizeBlobAsWebp(
              ~blob=fileBlob,
              ~filenameHint=s.name,
              ~quality=Constants.Media.exportSceneWebpQuality,
              ~maxWidth=Constants.Media.exportSceneMaxWidth,
              ~maxHeight=Constants.Media.exportSceneMaxWidth,
            ) {
            | Ok({blob: normalizedBlob, filename}) =>
              FormData.appendWithFilename(
                formData,
                `scene_${Belt.Int.toString(idx)}`,
                normalizedBlob,
                filename,
              )
              let scenePct = 15.0 +. 25.0 *. Int.toFloat(idx + 1) /. Int.toFloat(totalScenes)
              progress(
                scenePct,
                100.0,
                "Packaging scene " ++
                Int.toString(idx + 1) ++
                " of " ++
                Int.toString(totalScenes) ++ "...",
              )
              await appendScenesList(rest, idx + 1, ~signal)
            | Error(msg) => Error("Scene normalization failed for '" ++ s.name ++ "': " ++ msg)
            }
          | Error(msg) => Error("Scene packaging failed for '" ++ s.name ++ "': " ++ msg)
          }
        }
      }
    }
  }

  await appendScenesList(Belt.List.fromArray(exportScenes), 0, ~signal)
}
