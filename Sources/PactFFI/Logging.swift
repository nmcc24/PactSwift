internal import CPactFFI
internal import Foundation

/// Routes the Pact core's log to stderr, once per process.
///
/// The level comes from `PACT_LOG_LEVEL` (trace, debug, info, warn, error, off). Without it,
/// the 1.x variable `PACT_ENABLE_LOGGING=all` means debug, and the default is error.
package enum PactLogging {
  /// Installs the logger on the first call. Later calls, from any thread, do nothing.
  package static func bootstrap() {
    _ = once
  }

  private static let once: Void = {
    let filter = PactLogging.level(from: ProcessInfo.processInfo.environment)
    pactffi_logger_init()
    let attached = unsafe pactffi_logger_attach_sink("stderr", filter)
    guard attached == 0 else {
      PactLogging.report("could not attach the log sink (code \(attached)); logging stays off")
      return
    }
    let applied = pactffi_logger_apply()
    if applied != 0 {
      // -1: a logger is installed already, for example by the host app. Not an error.
      PactLogging.report("could not apply the logger (code \(applied)); logging stays as it is")
    }
  }()

  static func level(from environment: [String: String]) -> LevelFilter {
    switch environment["PACT_LOG_LEVEL"]?.lowercased() {
    case "trace": return LevelFilter_Trace
    case "debug": return LevelFilter_Debug
    case "info": return LevelFilter_Info
    case "warn", "warning": return LevelFilter_Warn
    case "error": return LevelFilter_Error
    case "off": return LevelFilter_Off
    default: break
    }
    return environment["PACT_ENABLE_LOGGING"] == "all" ? LevelFilter_Debug : LevelFilter_Error
  }

  /// Logs an error through the core, source `pactswift`. It is ERROR, not WARN, so the default
  /// level shows it.
  static func error(_ message: String) {
    unsafe pactffi_log_message("pactswift", "ERROR", message)
  }

  private static func report(_ message: String) {
    FileHandle.standardError.write(Data("pactswift: \(message)\n".utf8))
  }
}
