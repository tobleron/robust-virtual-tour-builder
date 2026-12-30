/* src/utils/LoggerConsole.res */

let enabled = ref(Constants.isDebugBuild())

/* A production build emits nothing, so a decision log is unreadable exactly
   where the evidence is wanted. A test build can opt in before the app boots
   with window.__VTB_DECISION_LOGS__ = true. */
let optedIn = () =>
  %raw(`Boolean(typeof window !== 'undefined' && window.__VTB_DECISION_LOGS__ === true)`)

let isEnabled = () => enabled.contents || optedIn()
let minLevel = ref(LoggerCommon.Info)
let enabledModules = ref(Belt.Set.String.empty)

/* A production build runs rsbuild with removeConsole, so every console call is
stripped from the bundle: no console output of any level survives, which is why
a decision log could not be read in the build where the evidence was wanted. The
opt-in therefore also writes to a bounded in-page buffer that the console
stripping cannot touch. Set window.__VTB_DECISION_LOGS__ = true (before or after
boot, it is read per call), then read window.__VTB_LOGS__. */
let pushToBuffer = (_module: string, _level: string, _message: string, _data): unit =>
  %raw(`(function(moduleName, level, message, data){
    try {
      if (typeof window === "undefined") return;
      if (window.__VTB_DECISION_LOGS__ !== true) return;
      var buffer = window.__VTB_LOGS__;
      if (!buffer) { buffer = []; window.__VTB_LOGS__ = buffer; }
      buffer.push({ t: Date.now(), module: moduleName, level: level, message: message, data: data === undefined ? null : data });
      if (buffer.length > 500) buffer.splice(0, buffer.length - 500);
    } catch (e) {}
  })(_module, _level, _message, _data)`)

let levelName = (level: LoggerCommon.level): string =>
  switch level {
  | Trace => "Trace"
  | Debug => "Debug"
  | Info => "Info"
  | Perf => "Perf"
  | Warn => "Warn"
  | Error => "Error"
  }

let logToConsole = (
  ~module_: string,
  ~level: LoggerCommon.level,
  ~message: string,
  ~data: option<JSON.t>,
) => {
  pushToBuffer(module_, levelName(level), message, data->LoggerCommon.optToNullable)
  if (
    isEnabled() &&
    LoggerCommon.levelPriority(level) >= LoggerCommon.levelPriority(minLevel.contents)
  ) {
    let hasFilter = Belt.Set.String.size(enabledModules.contents) > 0
    if !hasFilter || Belt.Set.String.has(enabledModules.contents, module_) {
      let color =
        Dict.get(LoggerCommon.moduleColors, module_)->Option.getOr(
          Dict.get(LoggerCommon.moduleColors, "Default")->Option.getOr("#64748b"),
        )
      let prefix = `%c[${module_}]%c`
      let prefixStyle = `color: ${color}; font-weight: bold;`
      let resetStyle = "color: inherit;"

      let consoleMethod = switch level {
      | Trace | Debug | Perf => "log"
      | Info => "info"
      | Warn => "warn"
      | Error => "error"
      }

      let callConsole: (string, string, string, string, string, Nullable.t<JSON.t>) => unit = %raw(`
        function(method, p1, p2, p3, msg, data) {
          if (data !== null && data !== undefined) {
            console[method](p1, p2, p3, msg, data);
          } else {
            console[method](p1, p2, p3, msg);
          }
        }
      `)

      callConsole(
        consoleMethod,
        prefix,
        prefixStyle,
        resetStyle,
        message,
        data->LoggerCommon.optToNullable,
      )
    }
  }
}
