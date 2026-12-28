/* src/utils/DraftRecord.res

   One record per project, keyed by the project id, describing the draft this
   device holds for it: which project it belongs to, what the work was, the
   server version it was written against, and which tab wrote it.

   Why it is keyed per project and not one slot for the origin: the draft used to
   live in a single slot shared by every project on the origin, so a draft from
   one project could be offered to another. The verifier caught the worst of it -
   opening project B showed a "changes were not restored" notice for work that
   belonged to A, and the restore button then wrote A's draft over B. The
   project id lives in the same record as the work so no consumer can compare one
   without the other, and a project with no record for it opens silently.

   Fourth instance of the same mistake in this app: a fact that belongs to one
   tab or one project kept where every tab and every project can write it. If you
   are about to store state for a tab or a project in a shared key, key it.

   The record is written only when this tab holds a change a person made. A load
   writes a draft for every project it opens; if that counted as a draft record,
   every project would carry a notice about work nobody did. */

let keyPrefix = "vtb_draft:"
let tabKey = "vtb_tab_id"

type t = {
  projectId: string,
  signature: string,
  savedAt: float,
  baseVersion: string,
  tabId: string,
}

let writeRaw: (string, string) => unit = %raw(`function(k, v){ try { window.localStorage.setItem(k, v); } catch (e) {} }`)
let readRaw: string => option<string> = %raw(`function(k){ try { var v = window.localStorage.getItem(k); return v === null ? undefined : v; } catch (e) { return undefined; } }`)
let removeRaw: string => unit = %raw(`function(k){ try { window.localStorage.removeItem(k); } catch (e) {} }`)

let decode: string => option<t> = %raw(`function(raw){
  try {
    var o = JSON.parse(raw);
    if (!o || typeof o.projectId !== 'string' || !o.projectId) return undefined;
    return {
      projectId: o.projectId,
      signature: typeof o.signature === 'string' ? o.signature : '',
      savedAt: typeof o.savedAt === 'number' ? o.savedAt : 0,
      baseVersion: typeof o.baseVersion === 'string' ? o.baseVersion : '',
      tabId: typeof o.tabId === 'string' ? o.tabId : '',
    };
  } catch (e) { return undefined; }
}`)

let encode: t => string = %raw(`function(r){ try { return JSON.stringify(r); } catch (e) { return ''; } }`)

/* Which tab wrote this draft. Session storage, because it is per tab by
   definition - the same reason the record is per project. */
let tabId = (): string =>
  try {
    switch Dom.Storage2.sessionStorage->Dom.Storage2.getItem(tabKey) {
    | Some(existing) if existing != "" => existing
    | _ =>
      let id =
        "tab-" ++ Belt.Float.toString(Date.now()) ++ "-" ++ Belt.Float.toString(Math.random())
      Dom.Storage2.sessionStorage->Dom.Storage2.setItem(tabKey, id)
      id
    }
  } catch {
  | _ => ""
  }

let keyFor = (~projectId: string) => keyPrefix ++ projectId

let write = (~projectId: string, ~signature: string, ~baseVersion: string) => {
  if projectId != "" && signature != "" {
    writeRaw(
      keyFor(~projectId),
      encode({projectId, signature, savedAt: Date.now(), baseVersion, tabId: tabId()}),
    )
  }
}

let read = (~projectId: string): option<t> =>
  if projectId == "" {
    None
  } else {
    readRaw(keyFor(~projectId))->Belt.Option.flatMap(decode)
  }

/* One record per project means one per project ever opened, so they have to be
   bounded or a busy browser slowly fills with drafts nobody will use again.
   Keep the newest `maxRecords`, and drop anything older than a week whatever its
   rank: a draft that old is not a draft, it is a leftover. */
let maxRecords = 10
let maxAgeMs = 7.0 *. 24.0 *. 60.0 *. 60.0 *. 1000.0

let prune = () => {
  try {
    let store = Dom.Storage2.localStorage
    let length = Dom.Storage2.length(store)
    let entries = ref([])
    for i in 0 to length - 1 {
      switch Dom.Storage2.key(store, i) {
      | Some(k) if String.startsWith(k, keyPrefix) =>
        switch readRaw(k)->Belt.Option.flatMap(decode) {
        | Some(r) => entries := [(k, r.savedAt), ...entries.contents]
        | None => removeRaw(k)
        }
      | _ => ()
      }
    }
    let now = Date.now()
    let tooOld = ((_, savedAt)) => now -. savedAt > maxAgeMs
    let oldest = items =>
      items->Belt.Array.reduce(None, (acc, item) =>
        switch acc {
        | None => Some(item)
        | Some(best) =>
          let (_, at) = item
          let (_, bestAt) = best
          Some(at < bestAt ? item : best)
        }
      )
    let items = ref(entries.contents)
    items.contents->Belt.Array.forEach(item => {
      let (k, _) = item
      if tooOld(item) {
        removeRaw(k)
      }
    })
    items := items.contents->Belt.Array.keep(item => !tooOld(item))
    while Array.length(items.contents) > maxRecords {
      switch oldest(items.contents) {
      | Some((k, _)) =>
        removeRaw(k)
        items := items.contents->Belt.Array.keep(item => {
          let (key, _) = item
          key != k
        })
      | None => items := []
      }
    }
  } catch {
  | _ => ()
  }
}

let clear = (~projectId: string) => {
  if projectId != "" {
    removeRaw(keyFor(~projectId))
  }
}
