extension PactError {
  /// Why a mock server did not start. It may gain properties, and conformances such as `Equatable`, in a 2.x
  /// release. Only PactSwift creates one.
  public struct StartFailure: Sendable, CustomStringConvertible {
    /// The code of `pactffi_create_mock_server_for_transport`: -3 when the port could not be bound or TLS could not
    /// be set up, -4 when the Pact core panicked.
    public let code: Int32
    /// What PactSwift and the Pact core know about the failure.
    public let message: String
    /// The reason the Pact core logged, for example "Address already in use (os error 48)". Nil when the core logged
    /// none, or when the host app installed its own logger before PactSwift's first call into the core.
    public let coreReason: String?

    package init(code: Int32, message: String, coreReason: String? = nil) {
      self.code = code
      self.message = message
      self.coreReason = coreReason
    }

    public var description: String {
      var text = "the mock server could not be started (code \(code)): \(coreReason ?? message)"
      if let hint = Self.hint(for: code) { text += "; \(hint)" }
      return text + "; \(PactError.logHint)"
    }

    /// What usually causes a code, where PactSwift knows.
    static func hint(for code: Int32) -> String? {
      switch code {
      case -3:
        "a macOS test hosted by a sandboxed app needs the entitlements com.apple.security.network.server and "
          + "com.apple.security.network.client, and many parallel runs can run out of open files"
      case -4:
        "after a panic the Pact core can fail every later start in this process, so the first failing test shows "
          + "the cause"
      default:
        nil
      }
    }
  }

  /// Why the pact file was not written. It may gain properties, and conformances such as `Equatable`, in a 2.x
  /// release. Only PactSwift creates one.
  public struct WriteFailure: Sendable, CustomStringConvertible {
    /// The pact file.
    public let path: String
    /// The code of `pactffi_write_pact_file`, or nil when the failure did not come from the Pact core.
    public let code: Int32?
    /// What PactSwift and the Pact core know about the failure.
    public let message: String

    package init(path: String, code: Int32?, message: String) {
      self.path = path
      self.code = code
      self.message = message
    }

    public var description: String {
      guard let code else { return "the pact file \(path) could not be written: \(message)" }
      return "the pact file \(path) could not be written (code \(code)): \(message); \(PactError.logHint)"
    }
  }
}
