@testable import PactFFI
import Testing

private let startCases: [(Int32, FFIError.StartFailure)] = [
  (-1, .invalidHandle),
  (-2, .invalidTransportConfig),
  (-3, .couldNotStart),
  (-4, .panicked),
  (-5, .invalidAddress),
  (-9, .unknown),
]

private let writeCases: [(Int32, FFIError.WriteFailure)] = [
  (1, .panicked),
  (2, .notWritten),
  (3, .serverNotFound),
  (9, .unknown),
]

@Test(.timeLimit(.minutes(2)), arguments: startCases)
func startCodeTable(_ code: Int32, _ expected: FFIError.StartFailure) {
  let error = FFIError.startFailure(code: code, message: "core said so")
  guard case .serverStartFailed(let actualCode, let reason, let message, _) = error else {
    Issue.record("unexpected error \(error)")
    return
  }
  #expect(actualCode == code)
  #expect(reason == expected)
  #expect(message.hasSuffix("core said so"))
  #expect(error.code == code)
  #expect(error.description.contains("code \(code)"))
  #expect(error.description.contains(message))
}

@Test(.timeLimit(.minutes(2)))
func startFailureDescriptionEndsWithTheCoreReason() {
  #expect(FFIError.startFailure(code: -3, coreReason: "r").description.hasSuffix("(r)"))
}

@Test(.timeLimit(.minutes(2)), arguments: writeCases)
func writeCodeTable(_ code: Int32, _ expected: FFIError.WriteFailure) {
  let error = FFIError.writeFailure(code: code, message: nil)
  guard case .pactFileWriteFailed(let actualCode, let reason, let message) = error else {
    Issue.record("unexpected error \(error)")
    return
  }
  #expect(actualCode == code)
  #expect(reason == expected)
  #expect(!message.isEmpty, "the header text alone is a message")
  #expect(error.code == code)
  #expect(error.description.contains("code \(code)"))
  #expect(error.description.contains(message))
}

@Test(.timeLimit(.minutes(2))) func errorsWithoutACodeHaveNone() {
  #expect(FFIError.invalidCString(argument: "x").code == nil)
  #expect(FFIError.mockServerNotFound(port: 1).description.contains("1"))
}
