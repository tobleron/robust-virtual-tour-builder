/* src/utils/ServerVersionHydrate.res

   Learn the version of a project this tab has just opened. Called at load, not
   at save: a version fetched at save time is the version that already includes
   somebody else's write, which makes every save look current. */

let hydrate = (~sessionId: string): Promise.t<unit> =>
  if sessionId == "" {
    Promise.resolve()
  } else {
    Api.ProjectApi.listProjectSnapshots(sessionId)->Promise.then(result => {
      switch result {
      | Ok(snapshots) =>
        switch Belt.Array.get(snapshots, 0) {
        | Some(newest) => ServerVersion.record(~sessionId, ~updatedAt=newest.createdAt)
        | None => ()
        }
      | Error(_) => ()
      }
      Promise.resolve()
    })
  }
