// Bindings for the small store that remembers the open project. The store is
// plain JS because index.js needs it before this bundle exists; the app needs
// the same answers while it saves.

@module("../site/LastProjectStore.js")
external remember: (~sessionId: string, ~label: string) => unit = "remember"

@module("../site/LastProjectStore.js")
external syncUrl: (~sessionId: string) => unit = "syncUrl"

@module("../site/LastProjectStore.js")
external readSessionId: unit => option<string> = "readSessionId"

@module("../site/LastProjectStore.js")
external clear: unit => unit = "clear"

@module("../site/LastProjectStore.js")
external savingBlockedReason: unit => option<string> = "savingBlockedReason"

@module("../site/LastProjectStore.js")
external unblockSaving: unit => unit = "unblockSaving"
