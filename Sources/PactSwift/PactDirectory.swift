package import Foundation

/// Where the pact files go when `Pact` gets no `directory`. The rules are the ones of 1.x.
package enum PactDirectory {
  package enum Platform: Sendable {
    case macOS, iOS

    package static var current: Platform {
      #if os(macOS)
      .macOS
      #else
      .iOS
      #endif
    }
  }

  /// An explicit directory wins. Otherwise:
  /// - macOS in the app sandbox (`APP_SANDBOX_CONTAINER_ID` is set): `<home>/Documents`; `PACT_OUTPUT_DIR` is
  ///   ignored.
  /// - macOS: `PACT_OUTPUT_DIR`, or `<home>/Documents`.
  /// - iOS: `PACT_OUTPUT_DIR`, or `/tmp/pacts`.
  ///
  /// An empty `PACT_OUTPUT_DIR` counts as unset. A relative path is used as given, so it is relative to the
  /// working directory.
  package static func resolve(
    explicit: URL?,
    environment: [String: String] = ProcessInfo.processInfo.environment,
    home: String = NSHomeDirectory(),
    platform: Platform = .current
  ) -> URL {
    if let explicit { return explicit }
    let configured = environment["PACT_OUTPUT_DIR"].flatMap { $0.isEmpty ? nil : $0 }
    let path: String
    switch platform {
    case .macOS:
      let documents = home + "/Documents"
      path = environment["APP_SANDBOX_CONTAINER_ID"] != nil ? documents : (configured ?? documents)
    case .iOS:
      path = configured ?? "/tmp/pacts"
    }
    return URL(fileURLWithPath: path, isDirectory: true)
  }
}
