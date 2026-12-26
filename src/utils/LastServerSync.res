let storageKey = "vtb_last_server_sync_at"
let draftProjectKey = "vtb_draft_project_id"
let storageKeyFor = (~sessionId: string) => storageKey ++ ":" ++ sessionId

let record = (~sessionId: string) => {
  try {
    Dom.Storage2.localStorage->Dom.Storage2.setItem(storageKeyFor(~sessionId), Belt.Float.toString(Date.now()))
  } catch {
  | _ => ()
  }
}

let read = (~sessionId: string): option<float> => {
  try {
    switch Dom.Storage2.localStorage->Dom.Storage2.getItem(storageKeyFor(~sessionId)) {
    | Some(raw) =>
      switch Belt.Float.fromString(raw) {
      | Some(parsed) if !Float.isNaN(parsed) => Some(parsed)
      | _ => None
      }
    | None => None
    }
  } catch {
  | _ => None
  }
}

let recordDraftProject = (~sessionId: string) => {
  try {
    Dom.Storage2.localStorage->Dom.Storage2.setItem(draftProjectKey, sessionId)
  } catch {
  | _ => ()
  }
}

let draftProjectId = (): option<string> => {
  try {
    Dom.Storage2.localStorage->Dom.Storage2.getItem(draftProjectKey)
  } catch {
  | _ => None
  }
}
