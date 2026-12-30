module SceneTagTab = {
  @react.component
  let make = (
    ~currentCategory: string,
    ~currentLabel: string,
    ~flickeringLabel: option<string>,
    ~customLabel: string,
    ~setCustomLabel: (string => string) => unit,
    ~handleSetCategory: (string, JsxEvent.Mouse.t) => unit,
    ~handleSelect: (string, JsxEvent.Mouse.t) => unit,
    ~handleApplyCustom: unit => unit,
    ~handleClear: unit => unit,
    ~handleRemoveAllUntagged: unit => unit,
  ) => <>
    <div className="px-3 pt-3 pb-2" onClick={e => JsxEvent.Mouse.stopPropagation(e)}>
      <div className="flex bg-slate-100 p-1 rounded-lg">
        <button
          className={`flex-1 py-0.5 text-[10px] font-semibold uppercase tracking-wider rounded-md transition-all focus:outline-none border border-transparent ${if (
              currentCategory == "indoor"
            ) {
              "bg-white text-primary shadow-sm border-slate-200"
            } else {
              "text-slate-400 hover:text-slate-600"
            }}`}
          onClick={e => handleSetCategory("indoor", e)}
        >
          {React.string("Indoor")}
        </button>
        <button
          className={`flex-1 py-0.5 text-[10px] font-semibold uppercase tracking-wider rounded-md transition-all focus:outline-none border border-transparent ${if (
              currentCategory == "outdoor"
            ) {
              "bg-white text-primary shadow-sm border-slate-200"
            } else {
              "text-slate-400 hover:text-slate-600"
            }}`}
          onClick={e => handleSetCategory("outdoor", e)}
        >
          {React.string("Outdoor")}
        </button>
      </div>
    </div>

    <Shadcn.DropdownMenu.Label
      className="text-[10px] font-semibold uppercase tracking-widest text-slate-500 pb-2 px-3 pt-1"
    >
      {React.string("Room Presets")}
    </Shadcn.DropdownMenu.Label>

    <div className="flex-1 overflow-y-auto custom-scrollbar">
      {Constants.roomLabelPresets
      ->Dict.toArray
      ->Belt.Array.keep(((cat, _)) => cat == currentCategory)
      ->Belt.Array.map(((category, labels)) => {
        <Shadcn.DropdownMenu.Group key={category}>
          <div className="px-3 py-1 flex items-center gap-2">
            <span className="text-[10px] font-semibold text-slate-400 uppercase tracking-tighter">
              {React.string(category)}
            </span>
            <div className="flex-1 h-px bg-slate-100" />
          </div>
          {labels
          ->Belt.Array.map(label => {
            let isActive = label == currentLabel
            let isFlickering = flickeringLabel == Some(label)
            <Shadcn.DropdownMenu.Item
              key={label}
              onClick={e => handleSelect(label, e)}
              className={`mx-1 my-0.5 px-2 py-1 text-[10px] font-semibold uppercase tracking-wide cursor-pointer
                ${isActive ? "bg-primary/10 text-primary" : "text-slate-600"}
                ${isFlickering ? "animate-flicker-orange-flat" : ""}
              `}
            >
              {React.string(label)}
            </Shadcn.DropdownMenu.Item>
          })
          ->React.array}
        </Shadcn.DropdownMenu.Group>
      })
      ->React.array}
    </div>

    <Shadcn.DropdownMenu.Separator />

    <div className="p-3 bg-slate-50/50" onClick={e => JsxEvent.Mouse.stopPropagation(e)}>
      <h3 className="text-[10px] font-semibold uppercase tracking-widest text-slate-400 mb-2">
        {React.string("Custom Label")}
      </h3>
      <div className="flex gap-1.5">
        <input
          type_="text"
          dataTestId="room-name-input"
          placeholder="Name..."
          value={customLabel}
          onChange={e => {
            let val = JsxEvent.Form.target(e)["value"]
            setCustomLabel(_ => val)
          }}
          onKeyDown={e => {
            JsxEvent.Keyboard.stopPropagation(e)
            if JsxEvent.Keyboard.key(e) == "Enter" {
              handleApplyCustom()
            }
          }}
          className="flex-1 min-w-0 bg-white border border-slate-200 rounded-md px-2 py-1 text-[11px] font-semibold text-slate-700 outline-none focus:border-primary transition-all"
        />
        <button
          onClick={_ => handleApplyCustom()}
          className="px-3 py-1 bg-primary text-white rounded-md text-[10px] font-semibold uppercase tracking-widest hover:bg-primary-light active:scale-95 transition-all shadow-sm"
        >
          {React.string("SET")}
        </button>
      </div>
      <button
        onClick={_ => handleClear()}
        className="w-full mt-2 py-1 bg-white border border-slate-200 text-slate-400 rounded-md text-[10px] font-semibold uppercase tracking-widest hover:bg-orange-50 hover:text-danger hover:border-danger/30 active:scale-95 transition-all"
      >
        {React.string("CLEAR LABEL")}
      </button>
      <button
        onClick={_ => handleRemoveAllUntagged()}
        className="w-full mt-2 py-1 bg-white border border-slate-200 text-slate-400 rounded-md text-[10px] font-semibold uppercase tracking-widest hover:bg-red-50 hover:text-danger hover:border-danger/30 active:scale-95 transition-all"
      >
        {React.string("REMOVE ALL UNTAGGED")}
      </button>
    </div>
  </>
}
