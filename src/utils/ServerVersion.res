/* src/utils/ServerVersion.res

   The version of the tour this tab is editing: the updatedAt the server gave us
   the last time it loaded or saved the project. Every save carries it, so a save
   based on a copy that has since changed somewhere else is refused instead of
   written over. */

let versions: Dict.t<string> = Dict.make()

let record = (~sessionId: string, ~updatedAt: string) => {
  if sessionId != "" && updatedAt != "" {
    Dict.set(versions, sessionId, updatedAt)
  }
}

let get = (~sessionId: string): option<string> => Dict.get(versions, sessionId)

let forSession = (~sessionId: option<string>): option<string> =>
  switch sessionId {
  | Some(id) => get(~sessionId=id)
  | None => None
  }

/* "Keep mine": the next save for this project is sent without a base version,
   which is the same as saying "I know I am overwriting what is there". */
let forget = (~sessionId: string) => {
  versions->Dict.delete(sessionId)->ignore
}
