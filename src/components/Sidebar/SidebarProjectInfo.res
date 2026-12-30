// @efficiency-role: ui-component

@react.component
let make = React.memo((
  ~localTourName,
  ~onTourNameChange,
  ~onTourNameCommit,
  ~onUploadClick,
  ~disabled=false,
) => {
  React.useEffect0(() => {
    Logger.initialized(~module_="SidebarProjectInfo")
    None
  })

  /* The tile is the one place a broker recognises a tour at a glance, so it
     shows the tour's own first panorama. Derived from state on every render,
     so reordering, deleting the first scene or loading another tour updates it
     with no extra bookkeeping. */
  let scenes = AppContext.useSceneSlice().scenes
  let coverUrl =
    switch Belt.Array.get(scenes, 0) {
    | Some(scene) => SceneItemDisplay.getThumbUrl(scene)
    | None => ""
    }
  let (coverFailed, setCoverFailed) = React.useState(() => false)

  <div className="flex flex-col bg-white border-b border-slate-200 shrink-0 z-20">
    <div className="flex items-stretch gap-3 p-4 pb-2">
      <button
        className="w-14 h-auto min-h-14 flex flex-col items-center justify-center gap-1 rounded-xl transition-all hover:brightness-110 hover:shadow-lg hover-lift active-push group overflow-hidden relative focus-visible:ring-2 focus-visible:ring-offset-2 focus-visible:outline-none sidebar-upload-btn shrink-0 text-white disabled:opacity-50 disabled:cursor-not-allowed disabled:hover:brightness-100 disabled:hover:shadow-none"
        onClick={_ => onUploadClick()}
        disabled={disabled}
        /* The cover button carried no accessible name: its only text is the
           hidden "Add" span and the image has alt="", so a keyboard user landed
           on a button a screen reader could only call "button". */
        ariaLabel="Add or change the project cover image"
      >
        {if coverUrl != "" && !coverFailed {
          <img
            src={coverUrl}
            alt=""
            dataTestId="project-cover"
            className="absolute inset-0 w-full h-full object-cover"
            onError={_ => setCoverFailed(_ => true)}
          />
        } else {
          <div
            dataTestId="project-cover-missing"
            className="absolute inset-0 bg-slate-700/60 flex items-center justify-center"
          />
        }}
        <div
          className="absolute inset-0 bg-gradient-to-b from-transparent via-white/10 to-transparent translate-x-[-150%] translate-y-[-150%] rotate-45 group-hover:translate-x-[150%] group-hover:translate-y-[150%] transition-transform duration-1000"
        />
        {if coverUrl != "" {
          <span
            className="absolute bottom-0.5 right-0.5 rounded-md bg-black/55 p-0.5 text-white"
          >
            <LucideIcons.Camera size=11 strokeWidth=2.5 />
          </span>
        } else {
          <LucideIcons.Camera className="text-white" size=24 strokeWidth=2.0 />
        }}
        <span
          className="text-[10px] font-semibold tracking-widest uppercase writing-vertical-lr hidden"
        >
          {React.string("Add")}
        </span>
      </button>

      <div className="flex-1 flex flex-col justify-center gap-1.5">
        <label className="sidebar-project-label" htmlFor="project-name-input">
          {React.string("Project Name")}
        </label>
        <input
          id="project-name-input"
          type_="text"
          className="sidebar-project-input disabled:opacity-50 disabled:cursor-not-allowed transition-opacity"
          placeholder={disabled ? "Resolving..." : "New Tour..."}
          value={localTourName}
          onChange={onTourNameChange}
          onBlur={onTourNameCommit}
          disabled={disabled}
        />
        <SaveStatusBadge
          onRetry={() => {
            /* "Keep mine": the tab's own copy is what the person chose, so the
               next save is sent without a base version and replaces what the
               server holds. */
            if SaveStatus.isConflict(SaveStatus.get()) {
              switch AppStateBridge.getState().sessionId {
              | Some(id) => ServerVersion.forget(~sessionId=id)
              | None => ()
              }
            }
            PersistenceLayer.flushNow(
              ~state=AppStateBridge.getState(),
              ~reason="save-status-retry",
            )
            SaveStatus.requestRetry()
          }}
          onLoadTheirs={() => {
            /* "Load theirs" means the person chose the server's copy, so the
               draft for this project has to go with it. The draft record lives
               in localStorage (DraftRecord), not in the autosave store: leaving
               it behind is why the next load found a draft it could not apply
               and the badge said "Not saved - last session's changes were not
               restored" over a project they had just picked. */
            switch AppStateBridge.getState().sessionId {
            | Some(id) => DraftRecord.clear(~projectId=id)
            | None => ()
            }
            UseSidebarProcessing.reloadPage()
          }}
        />
      </div>
    </div>
  </div>
})
