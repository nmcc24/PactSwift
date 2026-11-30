internal import CPactFFI

/// A failure reported by the Pact core, with the FFI code and message where the core gives them.
package enum FFIError: Error, Sendable, Hashable, CustomStringConvertible {
  case invalidCString(argument: String)
  case pactRejected(function: String, message: String)
  case interactionRejected(function: String, interaction: String, message: String)
  case invalidProviderStateParameters(interaction: String, message: String)
  case serverStartFailed(code: Int32, reason: StartFailure, message: String)
  case mockServerNotFound(port: UInt16)
  case malformedMismatches(json: String, message: String)
  case pactFileWriteFailed(code: Int32, reason: WriteFailure, message: String)
  case tlsCertificateUnavailable

  package enum StartFailure: Sendable, Hashable {
    case invalidHandle, invalidTransportConfig, couldNotStart, panicked, invalidAddress, unknown
  }

  package enum WriteFailure: Sendable, Hashable {
    case panicked, notWritten, serverNotFound, unknown
  }

  /// The raw FFI code, where there is one.
  package var code: Int32? {
    switch self {
    case .serverStartFailed(let code, _, _), .pactFileWriteFailed(let code, _, _): code
    default: nil
    }
  }

  package var description: String {
    switch self {
    case .invalidCString(let argument):
      "argument '\(argument)' contains a NUL character"
    case .pactRejected(let function, let message):
      "\(function) failed: \(message)"
    case .interactionRejected(let function, let interaction, let message):
      "\(function) failed for interaction '\(interaction)': \(message)"
    case .invalidProviderStateParameters(let interaction, let message):
      "provider state parameters of interaction '\(interaction)' are invalid: \(message)"
    case .serverStartFailed(let code, _, let message):
      "pactffi_create_mock_server_for_transport failed (code \(code)): \(message)"
    case .mockServerNotFound(let port):
      "no mock server on port \(port)"
    case .malformedMismatches(_, let message):
      "the mismatches JSON could not be decoded: \(message)"
    case .pactFileWriteFailed(let code, _, let message):
      "pactffi_write_pact_file failed (code \(code)): \(message)"
    case .tlsCertificateUnavailable:
      "the core has no TLS CA certificate"
    }
  }
}

extension FFIError {
  /// The header text of a `pactffi_create_mock_server_for_transport` failure code.
  static func startFailure(code: Int32, message: String? = nil) -> FFIError {
    let reason: StartFailure
    let header: String
    switch code {
    case -1: (reason, header) = (.invalidHandle, "an invalid pact handle was received")
    case -2: (reason, header) = (.invalidTransportConfig, "the transport config is not valid JSON")
    case -3: (reason, header) = (.couldNotStart, "the mock server could not be started")
    case -4: (reason, header) = (.panicked, "the core panicked")
    case -5: (reason, header) = (.invalidAddress, "the address is not valid")
    default: (reason, header) = (.unknown, "unknown error")
    }
    return .serverStartFailed(code: code, reason: reason, message: compose(header, message))
  }

  /// The header text of a `pactffi_write_pact_file` failure code.
  static func writeFailure(code: Int32, message: String? = nil) -> FFIError {
    let reason: WriteFailure
    let header: String
    switch code {
    case 1: (reason, header) = (.panicked, "the core panicked")
    case 2: (reason, header) = (.notWritten, "the pact file could not be written")
    case 3: (reason, header) = (.serverNotFound, "no mock server was found on the port")
    default: (reason, header) = (.unknown, "unknown error")
    }
    return .pactFileWriteFailed(code: code, reason: reason, message: compose(header, message))
  }

  /// `header`, followed by the core's own message when there is a new one.
  static func compose(_ header: String, _ coreMessage: String?) -> String {
    guard let coreMessage, !coreMessage.isEmpty else { return header }
    return "\(header): \(coreMessage)"
  }

  /// The core's last error on this thread, or nil. The core never clears it, so a caller that
  /// needs to know whether a call set it takes a snapshot before the call and uses
  /// ``newCoreMessage(since:)`` after it. Read it in the same synchronous function as the failing
  /// call: it is thread-local.
  static func coreMessage() -> String? {
    var capacity = 1024
    for _ in 0..<2 {
      var buffer = [CChar](repeating: 0, count: capacity)
      let length = buffer.withUnsafeMutableBufferPointer { (pointer) -> Int32 in
        unsafe pactffi_get_error_message(pointer.baseAddress, Int32(capacity))
      }
      if length == -2 {
        capacity = 64 * 1024
        continue
      }
      guard length > 0 else { return nil }
      let bytes = buffer.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }
      let text = String(decoding: bytes, as: UTF8.self)
      return text.isEmpty ? nil : text
    }
    return nil
  }

  /// The core's last error if it differs from the snapshot taken before the call.
  static func newCoreMessage(since snapshot: String?) -> String? {
    let now = coreMessage()
    return now == snapshot ? nil : now
  }
}
