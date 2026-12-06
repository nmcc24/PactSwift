import CPactFFI

/// A failure reported by the Pact core, with the FFI code and message where the core gives them.
package enum FFIError: Error, Sendable, Hashable, CustomStringConvertible {
  case invalidCString(argument: String)
  case pactRejected(function: String, message: String)
  case interactionRejected(function: String, interaction: String, message: String)
  case invalidProviderStateParameters(interaction: String, message: String)
  case serverStartFailed(code: Int32, reason: StartFailure, message: String, coreReason: String?)
  case mockServerNotFound(port: UInt16)
  case malformedMismatches(json: String, message: String)
  case pactFileWriteFailed(code: Int32, reason: WriteFailure, message: String)
  case tooManyValues(argument: String, count: Int)
  case verifierUnavailable(message: String?)
  case verifierRejected(function: String, code: Int32)

  package enum StartFailure: Sendable, Hashable {
    case invalidHandle, invalidTransportConfig, couldNotStart, panicked, invalidAddress, unknown
  }

  package enum WriteFailure: Sendable, Hashable {
    case panicked, notWritten, serverNotFound, unknown
  }

  /// The raw FFI code, where there is one.
  package var code: Int32? {
    switch self {
    case .serverStartFailed(let code, _, _, _), .pactFileWriteFailed(let code, _, _), .verifierRejected(_, let code): code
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
    case .serverStartFailed(let code, _, let message, let coreReason):
      "pactffi_create_mock_server_for_transport failed (code \(code)): \(message)" + (coreReason.map { " (\($0))" } ?? "")
    case .mockServerNotFound(let port):
      "no mock server on port \(port)"
    case .malformedMismatches(_, let message):
      "the mismatches JSON could not be decoded: \(message)"
    case .pactFileWriteFailed(let code, _, let message):
      "pactffi_write_pact_file failed (code \(code)): \(message)"
    case .tooManyValues(let argument, let count):
      "argument '\(argument)' has \(count) values; the core takes at most \(UInt16.max)"
    case .verifierUnavailable(let message):
      Self.compose("pactffi_verifier_new_for_application returned NULL", message)
    case .verifierRejected(let function, let code):
      "\(function) returned \(code)"
    }
  }
}

extension FFIError {
  /// The header text of a `pactffi_create_mock_server_for_transport` failure code.
  static func startFailure(code: Int32, message: String? = nil, coreReason: String? = nil) -> FFIError {
    let reason: StartFailure
    let header: String
    switch code {
    case -1: (reason, header) = (.invalidHandle, "an invalid pact handle was received")
    case -2: (reason, header) = (.invalidTransportConfig, "the transport config is not valid JSON")
    case -3: (reason, header) = (.couldNotStart, "the port could not be bound, or TLS could not be set up")
    case -4: (reason, header) = (.panicked, "the core panicked")
    case -5: (reason, header) = (.invalidAddress, "the address is not valid")
    default: (reason, header) = (.unknown, "unknown error")
    }
    return .serverStartFailed(code: code, reason: reason, message: compose(header, message), coreReason: coreReason)
  }

  /// The header text of a `pactffi_write_pact_file` failure code.
  static func writeFailure(code: Int32, message: String? = nil) -> FFIError {
    let reason: WriteFailure
    let header: String
    switch code {
    case 1: (reason, header) = (.panicked, "the core panicked")
    case 2: (reason, header) = (.notWritten, "the Pact core reported an I/O error")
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

  /// Clears the core's last error on this thread. Call it right before a core call whose failure message
  /// ``coreMessage()`` then reads: reading the slot empties it, but a call that fails without a message leaves
  /// an older message in place.
  static func clearCoreMessage() {
    var byte: CChar = 0
    _ = unsafe pactffi_get_error_message(&byte, 1)
  }

  /// Takes the core's last error on this thread, or nil. Reading empties the slot (`pactffi_get_error_message`
  /// takes the message), so there is one read only, into a 64 KiB buffer; a longer message is lost, and the
  /// result says so.
  /// Read it in the same synchronous function as the failing call, after ``clearCoreMessage()`` before that call:
  /// the slot is thread-local.
  static func coreMessage() -> String? {
    let capacity = 64 * 1024
    var buffer = [CChar](repeating: 0, count: capacity)
    let length = buffer.withUnsafeMutableBufferPointer { (pointer) -> Int32 in
      unsafe pactffi_get_error_message(pointer.baseAddress, Int32(capacity))
    }
    if length == -2 { return "(the Pact core's message was longer than \(capacity) bytes)" }
    guard length > 0 else { return nil }
    let bytes = buffer.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }
    let text = String(decoding: bytes, as: UTF8.self)
    return text.isEmpty ? nil : text
  }
}
