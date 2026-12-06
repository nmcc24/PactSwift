import CPactFFI
import Foundation

/// A log level, in the core's terms. It is mapped to the core's `LevelFilter` in one place.
enum LogLevel: Sendable, Equatable {
  case trace, debug, info, warn, error, off

  var filter: LevelFilter {
    switch self {
    case .trace: return LevelFilter_Trace
    case .debug: return LevelFilter_Debug
    case .info: return LevelFilter_Info
    case .warn: return LevelFilter_Warn
    case .error: return LevelFilter_Error
    case .off: return LevelFilter_Off
    }
  }
}

/// What the one-time installation of the core's logger did. `applyStatus` is nil when the sink failed.
struct LogInstallation: Sendable, Equatable {
  let sinkStatus: Int32
  /// The in-memory sink's status; nil when the stderr sink failed first.
  let bufferStatus: Int32?
  let applyStatus: Int32?
}

/// Routes the Pact core's log to stderr, once per process, and keeps its ERROR lines in the core's in-memory buffer as
/// well, which PactSwift empties (see `CoreLog`). The first call also decides the core's usage tracking
/// (`UsageTracking.apply()`), before the core's logger or runtime exists.
///
/// The level comes from `PACT_LOG_LEVEL` (trace, debug, info, warn, error, off). Without it,
/// the 1.x variable `PACT_ENABLE_LOGGING=all` means debug, and the default is error.
package enum PactLogging {
  /// Installs the logger on the first call. Later calls, from any thread, do nothing.
  package static func bootstrap() {
    _ = once
  }

  /// What the installation did, for tests.
  static var installation: LogInstallation { once }

  private static let once: LogInstallation = {
    // First, before any core call: no core thread may read the environment while this writes.
    UsageTracking.apply()
    let filter = PactLogging.level(from: ProcessInfo.processInfo.environment).filter
    pactffi_logger_init()
    let attached = unsafe pactffi_logger_attach_sink("stderr", filter)
    guard attached == 0 else {
      PactLogging.report("could not attach the log sink (code \(attached)); logging stays off")
      return LogInstallation(sinkStatus: attached, bufferStatus: nil, applyStatus: nil)
    }
    // A second sink, at ERROR whatever PACT_LOG_LEVEL says, so that a failed start can say why: the core logs the
    // reason of a failed start, with no log ID, into its "global" buffer, which `CoreLog.drainGlobal()` empties.
    let buffered = unsafe pactffi_logger_attach_sink("buffer", LevelFilter_Error)
    if buffered != 0 {
      PactLogging.report("could not attach the in-memory log sink (code \(buffered)); a failed start will not say why")
    }
    let applied = pactffi_logger_apply()
    if applied != 0 {
      // -1: a logger is installed already, for example by the host app. Not an error.
      PactLogging.report("could not apply the logger (code \(applied)); logging stays as it is")
    }
    return LogInstallation(sinkStatus: attached, bufferStatus: buffered, applyStatus: applied)
  }()

  static func level(from environment: [String: String]) -> LogLevel {
    switch environment["PACT_LOG_LEVEL"]?.lowercased() {
    case "trace": return .trace
    case "debug": return .debug
    case "info": return .info
    case "warn", "warning": return .warn
    case "error": return .error
    case "off": return .off
    default: break
    }
    return environment["PACT_ENABLE_LOGGING"] == "all" ? .debug : .error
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
