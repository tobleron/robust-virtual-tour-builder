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

let signatureKey = "vtb_draft_signature"

/* What the draft actually contains, so a boot can tell a draft that differs
   from the server copy from one that is simply newer because opening the
   project wrote it. Two drafts with the same signature are the same work. */
let recordDraftSignature = (~signature: string) => {
  try {
    Dom.Storage2.localStorage->Dom.Storage2.setItem(signatureKey, signature)
  } catch {
  | _ => ()
  }
}

let readDraftSignature = (): option<string> => {
  try {
    Dom.Storage2.localStorage->Dom.Storage2.getItem(signatureKey)
  } catch {
  | _ => None
  }
}

let draftProjectId = (): option<string> => {
  try {
    Dom.Storage2.localStorage->Dom.Storage2.getItem(draftProjectKey)
  } catch {
  | _ => None
  }
}

let serverSignatureKey = "vtb_server_signature"

/* The signature of the work the server last accepted for this project. A local
   save compares against it to decide whether this device holds anything the
   server does not: a save that carries exactly what was already sent is not a
   draft, and recording one made every reopened project claim that changes had
   been left behind. */
let serverSignatureKeyFor = (~sessionId: string) => serverSignatureKey ++ ":" ++ sessionId

let recordServerSignature = (~sessionId: string, ~signature: string) => {
  if sessionId != "" && signature != "" {
    try {
      Dom.Storage2.localStorage->Dom.Storage2.setItem(
        serverSignatureKeyFor(~sessionId),
        signature,
      )
    } catch {
    | _ => ()
    }
  }
}

let readServerSignature = (~sessionId: string): option<string> => {
  try {
    switch Dom.Storage2.localStorage->Dom.Storage2.getItem(serverSignatureKeyFor(~sessionId)) {
    | Some(value) if value != "" => Some(value)
    | _ => None
    }
  } catch {
  | _ => None
  }
}
