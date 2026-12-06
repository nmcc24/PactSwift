import CPactFFI
import Foundation

/// The Pact core's in-memory "global" log buffer: lines logged with no log ID, at ERROR (see `PactLogging`).
///
/// Only `PactCoreActor` drains "global". A drain from another thread could take a start's line between the start's
/// two drains, and its reason would be lost. A host app that uses `pact_ffi` with its own "buffer" sink and reads
/// "global" itself loses the lines that PactSwift's drains take.
enum CoreLog {
  /// Returns and empties the buffer. Empty when the buffer sink is not installed, for example because the host app
  /// installed its own logger first. It runs on the core's executor, so that it cannot interleave with a start.
  @PactCoreActor
  static func drainGlobal() -> String {
    unsafe takeOwnedConstCString(pactffi_fetch_log_buffer(nil)) ?? ""
  }

  /// The core's text (`pact_ffi` 0.5.14, `mock_server/mod.rs`) before the reason of a failed start (code -3).
  /// A core upgrade that changes it fails `startOnABoundPortFails`.
  static let startFailureMarkers = [
    "Failed to start mock server - ",
    "Failed to configure TLS for HTTPS mock server - ",
    "Failed to configure mock server transport ",
  ]

  /// The reason the core logged for a failed start, from the last line that has one, or nil.
  static func startReason(in log: String) -> String? {
    for line in log.split(whereSeparator: \.isNewline).reversed() {
      for marker in startFailureMarkers {
        if let range = line.range(of: marker) {
          let reason = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
          return reason.isEmpty ? nil : reason
        }
      }
    }
    return nil
  }
}
