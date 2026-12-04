internal import Foundation

/// Turns off the Pact core's anonymous usage tracking, unless the user opts in with `PACT_DO_NOT_TRACK=false`.
///
/// The core sends an event to Google Analytics unless the variable it reads is exactly `true`. It reads
/// `PACT_DO_NOT_TRACK`, and `pact_do_not_track` only when the upper-case name is absent. A value that is present but
/// empty counts as present. This type mirrors that lookup, and leaves the environment alone only for an explicit
/// `false`. Any other value (`1`, `TRUE`, `yes`) means tracking stays off, so it is set to `true`.
///
/// `apply()` must run before the first core call that can start the core's runtime threads or send an event.
/// `PactLogging.bootstrap()` calls it first, and every such entry point calls `bootstrap()` before it calls the core,
/// so no Rust thread reads the environment while it writes.
///
/// PactSwift decides once, at its first call into the core. A later change to the variable in the host process (an
/// `unsetenv`, or a value other than `true` or `false`) is not corrected, and can turn tracking back on.
///
/// The write happens once per process, from `PactLogging`'s lazy initialiser, and only when the variable is not
/// `true` or `false` already. The residual risk is a `getenv` on another thread of the host process racing that
/// single `setenv`: Swift Testing and XCTest read the environment on their own threads while the first test runs.
/// `setenv` is not guaranteed to be safe against a concurrent `getenv`. It is one write, early, only when needed, and
/// it is never repeated.
enum UsageTracking {
  static let upperName = "PACT_DO_NOT_TRACK"
  static let lowerName = "pact_do_not_track"

  /// Whether PactSwift should set `PACT_DO_NOT_TRACK=true`: true unless the core's value is exactly `false`.
  static func shouldDisable(environment: [String: String]) -> Bool {
    value(in: environment) != "false"
  }

  /// Whether `apply()` must write: tracking should be off and the core would not read `true` already. An empty or
  /// other value of the upper-case name needs an overwrite, because the core reads it before the lower-case name.
  static func needsWrite(environment: [String: String]) -> Bool {
    shouldDisable(environment: environment) && value(in: environment) != "true"
  }

  /// Sets `PACT_DO_NOT_TRACK=true` in this process when `needsWrite` holds. A failed write is reported on standard
  /// error, because tracking then stays on.
  static func apply() {
    guard needsWrite(environment: current()) else { return }
    let status = unsafe setenv(upperName, "true", 1)
    if status != 0 {
      FileHandle.standardError.write(
        Data("pactswift: could not set \(upperName)=true (code \(status)); the Pact core's usage tracking may stay on\n".utf8))
    }
  }

  /// The value the core reads: the upper-case name first, then the lower-case one.
  private static func value(in environment: [String: String]) -> String? {
    environment[upperName] ?? environment[lowerName]
  }

  private static func current() -> [String: String] {
    var environment: [String: String] = [:]
    for name in [upperName, lowerName] {
      if let pointer = unsafe getenv(name) {
        environment[name] = unsafe String(cString: pointer)
      }
    }
    return environment
  }
}
