/* tests/unit/SaveIntent_v.test.res */
/* A tab writes only when a person changed something in it. The load path
   changes the project on its own - room names are normalised, a thumbnail is
   patched, the project arrives - and a tab that saved on those advanced the
   server's version and made the tab holding the real edit stale. */
open Vitest
open Actions
open Types

let createScene = name => {
  let sc: Types.scene = {
    id: name,
    name,
    file: Obj.magic(name),
    tinyFile: None,
    originalFile: None,
    hotspots: [],
    category: "indoor",
    floor: "ground",
    label: "",
    quality: None,
    colorGroup: None,
    _metadataSource: "user",
    categorySet: false,
    labelSet: false,
    isAutoForward: false,
    sequenceId: 1,
  }
  sc
}

let stateWithScenes = (~scenes: array<Types.scene>): Types.state => {
  let inventory = scenes->Belt.Array.reduce(Belt.Map.String.empty, (acc, s) => {
    acc->Belt.Map.String.set(s.id, ({scene: s, status: Active}: Types.sceneEntry))
  })
  let sceneOrder = scenes->Belt.Array.map(s => s.id)
  {...State.initialState, inventory, sceneOrder, activeIndex: 0}
}

describe("save intent", () => {
  test("a change a person makes marks the tab dirty", t => {
    SaveIntent.clear()
    let state = stateWithScenes(~scenes=[createScene("scene1.webp")])
    let _ = Reducer.reducer(state, SetTourName("My tour"))
    t->expect(SaveIntent.isDirty())->Expect.toBe(true)
  })

  test("loading a different project clears it", t => {
    let state = stateWithScenes(~scenes=[createScene("scene1.webp")])
    let payloadA = JSON.parseOrThrow(`{"tourName": "Loaded", "scenes": [{"id": "p1", "name": "a.webp", "file": "a.webp", "hotspots": []}]}`)
    /* A load first, so the person-edit mark this rule compares against is this
       test's own and not a leftover from the test above. */
    let loadedA = Reducer.reducer(state, LoadProject(payloadA))
    SaveIntent.markDirty()
    SaveIntent.markLoadRequest(~caller="test")
    let payloadB = JSON.parseOrThrow(`{"tourName": "Another", "scenes": [{"id": "q1", "name": "b.webp", "file": "b.webp", "hotspots": []}]}`)
    let _ = Reducer.reducer(loadedA, LoadProject(payloadB))
    t->expect(SaveIntent.isDirty())->Expect.toBe(false)
  })

  test("a name typed before the load was asked for does not follow it", t => {
    /* The other direction, and the reason the rule is about timing rather than
       about the screen being empty: a person renames the tour they are looking
       at and then opens a different project. The incoming project wins. */
    let state = stateWithScenes(~scenes=[createScene("scene1.webp")])
    let _ = Reducer.reducer(state, LoadProject(JSON.parseOrThrow(`{"tourName": "Old Tour", "scenes": [{"id": "p1", "name": "a.webp", "file": "a.webp", "hotspots": []}]}`)))
    let renamed = Reducer.reducer(state, SetTourName("Name For The Old Tour"))
    t->expect(renamed.tourName)->Expect.toEqual("Name For The Old Tour")
    SaveIntent.markLoadRequest(~caller="test")
    let payload = JSON.parseOrThrow(`{"tourName": "Another Project", "scenes": [{"id": "q1", "name": "b.webp", "file": "b.webp", "hotspots": []}]}`)
    let loaded = Reducer.reducer(renamed, LoadProject(payload))
    t->expect(loaded.tourName)->Expect.toEqual("Another Project")
  })

  test("a load onto an empty screen keeps a name typed before it arrived", t => {
    /* The reopen case in the repro: the project's own response is late, the
       person renames an editor that has no rooms yet, and the load lands. The
       load replaced nothing, so the name and the intent to save it must both
       survive. */
    let empty = State.initialState
    let _ = Reducer.reducer(empty, LoadProject(JSON.parseOrThrow(`{"tourName": "Loaded", "scenes": [{"id": "p1", "name": "a.webp", "file": "a.webp", "hotspots": []}]}`)))
    SaveIntent.markLoadRequest(~caller="test")
    let typed = Reducer.reducer(empty, SetTourName("Renamed Before The Load Landed"))
    t->expect(SaveIntent.isDirty())->Expect.toBe(true)
    let payload = JSON.parseOrThrow(`{"tourName": "Loaded", "scenes": [{"id": "p1", "name": "a.webp", "file": "a.webp", "hotspots": []}]}`)
    let loaded = Reducer.reducer(typed, LoadProject(payload))
    t->expect(SaveIntent.isDirty())->Expect.toBe(true)
    t->expect(loaded.tourName)->Expect.toEqual("Renamed Before The Load Landed")
  })

  test("an action between the edit and the load does not erase the edit", t => {
    /* "Has a person edited since the last load" is answered by a mark only a
       load may move. Advancing it on every action meant a tick or a commit
       between the rename and the arriving load erased the answer, and the load
       cleared the edit as if the tab had never been touched. */
    let state = stateWithScenes(~scenes=[createScene("scene1.webp")])
    let payloadA = JSON.parseOrThrow(`{"tourName": "Loaded", "scenes": [{"id": "p1", "name": "a.webp", "file": "a.webp", "hotspots": []}]}`)
    let loaded = Reducer.reducer(state, LoadProject(payloadA))
    SaveIntent.markLoadRequest(~caller="test")
    let edited = Reducer.reducer(loaded, SetTourName("Renamed By A Person"))
    let _afterTick = Reducer.reducer(edited, SetIsTeasing(false))
    let payloadB = JSON.parseOrThrow(`{"tourName": "Loaded", "scenes": [{"id": "p1", "name": "a.webp", "file": "a.webp", "hotspots": []}, {"id": "p2", "name": "b.webp", "file": "b.webp", "hotspots": []}]}`)
    let _ = Reducer.reducer(_afterTick, LoadProject(payloadB))
    t->expect(SaveIntent.isDirty())->Expect.toBe(true)
  })

  test("a load of the same project keeps a person's edit to be saved", t => {
    /* The reopen bug, second half. The name was preserved and the intent was
       not: the load cleared it, the badge said "All changes saved" and the
       autosave found nothing dirty to send, so the rename never reached the
       server. The payload here is the same project carrying more than the
       screen has, which is what makes the load look like a replacement and
       clear the intent. */
    let state = stateWithScenes(~scenes=[createScene("scene1.webp")])
    let payloadA = JSON.parseOrThrow(`{"tourName": "Loaded", "scenes": [{"id": "p1", "name": "a.webp", "file": "a.webp", "hotspots": []}]}`)
    let loaded = Reducer.reducer(state, LoadProject(payloadA))
    /* The load is asked for, then the person renames while it is in flight. */
    SaveIntent.markLoadRequest(~caller="test")
    let edited = Reducer.reducer(loaded, SetTourName("Renamed By A Person"))
    t->expect(SaveIntent.isDirty())->Expect.toBe(true)
    let payloadB = JSON.parseOrThrow(`{"tourName": "Loaded", "scenes": [{"id": "p1", "name": "a.webp", "file": "a.webp", "hotspots": []}, {"id": "p2", "name": "b.webp", "file": "b.webp", "hotspots": []}]}`)
    let _ = Reducer.reducer(edited, LoadProject(payloadB))
    t->expect(SaveIntent.isDirty())->Expect.toBe(true)
  })

  test("a load that hands back what is already on screen does not clear it", t => {
    /* The reopen bug: a load landing after a rename replaced nothing, and its
       clear threw the rename's intent away, so the autosave never sent it. */
    let state = stateWithScenes(~scenes=[createScene("scene1.webp")])
    let payload = JSON.parseOrThrow(`{"tourName": "Loaded", "scenes": [{"id": "p1", "name": "a.webp", "file": "a.webp", "hotspots": []}]}`)
    let loaded = Reducer.reducer(state, LoadProject(payload))
    SaveIntent.markDirty()
    let _ = Reducer.reducer(loaded, LoadProject(payload))
    t->expect(SaveIntent.isDirty())->Expect.toBe(true)
  })

  test("clearUnlessSameContent clears only when the content changed", t => {
    SaveIntent.markDirty()
    SaveIntent.clearUnlessSameContent(~before="same", ~after="same")
    t->expect(SaveIntent.isDirty())->Expect.toBe(true)
    SaveIntent.clearUnlessSameContent(~before="old", ~after="new")
    t->expect(SaveIntent.isDirty())->Expect.toBe(false)
  })

  test("a person's edit counts, a load and a draft restore do not", t => {
    /* The definition of "a person edited since this load", pinned where it
       belongs. A guard that asked isDirty instead skipped a legitimate draft
       restore and told the person their work had not been restored: the load path
       and the restore both mark the tab dirty for their own reasons. */
    let state = stateWithScenes(~scenes=[createScene("scene1.webp")])
    let before = SaveIntent.personEditCount()

    let _ = Reducer.reducer(state, SetTourName("Typed By A Person"))
    t->expect(SaveIntent.personEditedSince(before))->Expect.toBe(true)

    let afterTyping = SaveIntent.personEditCount()
    let payload = JSON.parseOrThrow(`{"tourName": "From The Server", "scenes": [{"id": "p1", "name": "a.webp", "file": "a.webp", "hotspots": []}]}`)
    let _ = Reducer.reducer(state, LoadProject(payload))
    t->expect(SaveIntent.personEditedSince(afterTyping))->Expect.toBe(false)

    let afterLoad = SaveIntent.personEditCount()
    SaveIntent.applyFromElsewhere()
    t->expect(SaveIntent.personEditedSince(afterLoad))->Expect.toBe(false)
    t->expect(SaveIntent.isDirty())->Expect.toBe(true)
  })

  test("a load after a person's rename keeps the person's name", t => {
    /* The load replaces the project's name with the payload's. When the payload
       is the same project and the person typed since the last load, the payload
       is the older copy: adopting its name loses the edit, and the save then has
       nothing to send. Everything else from the payload still applies. */
    let payload = JSON.parseOrThrow(`{"sessionId": "s1", "tourName": "Server Name", "scenes": [{"id": "p1", "name": "a.webp", "file": "a.webp", "hotspots": []}]}`)
    let base = stateWithScenes(~scenes=[createScene("scene1.webp")])
    let state = {...base, sessionId: Some("s1")}
    /* A load first, so the mark is the person-edit count at that moment. */
    let loaded = Reducer.reducer(state, LoadProject(payload))
    let typed = Reducer.reducer(loaded, SetTourName("Typed By A Person"))
    t->expect(typed.tourName)->Expect.toBe("Typed By A Person")
    let afterLateLoad = Reducer.reducer(typed, LoadProject(payload))
    t->expect(afterLateLoad.tourName)->Expect.toBe("Typed By A Person")
    /* The load still applied: the payload's scenes are in, only the name is kept. */
    t->expect(Belt.Array.length(afterLateLoad.sceneOrder))->Expect.toBe(1)
  })

  test("a load with no person edit since adopts the payload's name", t => {
    let payload = JSON.parseOrThrow(`{"sessionId": "s2", "tourName": "Server Name", "scenes": [{"id": "p1", "name": "a.webp", "file": "a.webp", "hotspots": []}]}`)
    let base = stateWithScenes(~scenes=[createScene("scene1.webp")])
    let state = {...base, sessionId: Some("s2")}
    /* The load is asked for here, and nobody types after that. */
    SaveIntent.markLoadRequest(~caller="test")
    let loaded = Reducer.reducer(state, LoadProject(payload))
    t->expect(loaded.tourName)->Expect.toBe("Server Name")
  })

  test("a successful save clears it", t => {
    SaveIntent.markDirty()
    SaveIntent.clear()
    t->expect(SaveIntent.isDirty())->Expect.toBe(false)
  })

  test("the name normalisation the load runs does not mark it dirty", t => {
    SaveIntent.clear()
    let state = stateWithScenes(~scenes=[createScene("scene1.webp")])
    let _ = Reducer.reducer(state, SyncSceneNames)
    t->expect(SaveIntent.isDirty())->Expect.toBe(false)
  })
})
