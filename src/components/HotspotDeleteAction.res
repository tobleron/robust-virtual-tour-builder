/* src/components/HotspotDeleteAction.res */
/* One way to delete a hotspot, for the two controls that offer it: the hover
   control on a preview arrow and "Delete Link" in the hotspot menu. Each used
   to carry its own copy, and only the menu's saved the removal to the project -
   so a hotspot deleted from the arrow came back on the next load. The shared
   module exists because the two callers cannot import each other: HotspotManager
   pulls in HotspotManagerSupport, which pulls in PreviewArrow, which pulls in
   PreviewArrowSupport. */

let deleteHotspot = async (sceneIndex: int, hotspotIndex: int) => {
  let _ = await OptimisticAction.execute(
    ~action=Actions.RemoveHotspot(sceneIndex, hotspotIndex),
    ~apiCall=state => {
      switch state.sessionId {
      | Some(sid) =>
        let projectData = ProjectSystem.encodeProjectFromState(state)
        Api.ProjectApi.saveProject(sid, projectData)
      | None => Promise.resolve(Ok())
      }
    },
  )
}
