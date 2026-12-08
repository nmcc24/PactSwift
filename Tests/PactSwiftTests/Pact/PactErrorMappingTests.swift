import Foundation
import PactFFI
import PactSwift
import Testing

/// One row of the mapping table that goes through an `init(...)` mapper.
struct MappingCase: Sendable, CustomTestStringConvertible {
  var name: String
  var make: @Sendable () -> PactError
  var check: @Sendable (PactError) -> Bool
  var testDescription: String { name }
}

private let mappingCases: [MappingCase] = [
  MappingCase(
    name: "handle: invalidCString",
    make: { PactError(handleFailure: .invalidCString(argument: "consumer")) },
    check: { if case .invalidPact(let failure) = $0 { failure.reason == "consumer contains a NUL character" } else { false } }
  ),
  MappingCase(
    name: "handle: pactRejected",
    make: { PactError(handleFailure: .pactRejected(function: "pactffi_new_pact", message: "no")) },
    check: { if case .invalidPact(let failure) = $0 { failure.reason == "pactffi_new_pact failed: no" } else { false } }
  ),
  MappingCase(
    name: "handle: other",
    make: { PactError(handleFailure: .mockServerNotFound(port: 1)) },
    check: { if case .coreFailure = $0 { true } else { false } }
  ),
  MappingCase(
    name: "add: invalidCString",
    make: { PactError(addFailure: .invalidCString(argument: "body"), description: "d") },
    check: {
      if case .invalidInteraction(let failure) = $0 {
        failure.interactionDescription == "d" && failure.reason == "body contains a NUL character"
      } else { false }
    }
  ),
  MappingCase(
    name: "add: interactionRejected",
    make: {
      PactError(
        addFailure: .interactionRejected(function: "pactffi_with_request", interaction: "d", message: "m"),
        description: "d"
      )
    },
    check: {
      if case .invalidInteraction(let failure) = $0 {
        failure.interactionDescription == "d" && failure.reason == "pactffi_with_request failed: m"
      } else { false }
    }
  ),
  MappingCase(
    name: "add: invalidProviderStateParameters",
    make: { PactError(addFailure: .invalidProviderStateParameters(interaction: "d", message: "m"), description: "d") },
    check: {
      if case .invalidInteraction(let failure) = $0 {
        failure.reason == "provider state parameters are invalid: m"
      } else { false }
    }
  ),
  MappingCase(
    name: "add: other",
    make: { PactError(addFailure: .mockServerNotFound(port: 1), description: "d") },
    check: { if case .coreFailure = $0 { true } else { false } }
  ),
  MappingCase(
    name: "start: serverStartFailed",
    make: {
      PactError(
        startFailure: .serverStartFailed(code: -3, reason: .couldNotStart, message: "could not start", coreReason: nil))
    },
    check: {
      if case .serverStartFailed(let failure) = $0 { failure.code == -3 && failure.message == "could not start" } else { false }
    }
  ),
  MappingCase(
    name: "start: serverStartFailed with a core reason",
    make: {
      PactError(
        startFailure: .serverStartFailed(
          code: -3, reason: .couldNotStart, message: "m", coreReason: "Address already in use (os error 48)"))
    },
    check: {
      if case .serverStartFailed(let failure) = $0 { failure.coreReason == "Address already in use (os error 48)" } else { false }
    }
  ),
  MappingCase(
    name: "start: other",
    make: { PactError(startFailure: .invalidCString(argument: "address")) },
    check: { if case .coreFailure = $0 { true } else { false } }
  ),
  MappingCase(
    name: "mismatches: mockServerNotFound",
    make: { PactError(mismatchFailure: .mockServerNotFound(port: 7)) },
    check: { if case .coreFailure(let failure) = $0 { failure.message == "no mock server on port 7" } else { false } }
  ),
  MappingCase(
    name: "mismatches: malformedMismatches",
    make: { PactError(mismatchFailure: .malformedMismatches(json: "{", message: "bad")) },
    check: { if case .coreFailure = $0 { true } else { false } }
  ),
  MappingCase(
    name: "write: pactFileWriteFailed",
    make: {
      PactError(writeFailure: .pactFileWriteFailed(code: 2, reason: .notWritten, message: "not written"), path: "/p/a-b.json")
    },
    check: {
      if case .pactFileWriteFailed(let failure) = $0 {
        failure.path == "/p/a-b.json" && failure.code == 2 && failure.message == "not written"
      } else { false }
    }
  ),
  MappingCase(
    name: "write: invalidCString",
    make: { PactError(writeFailure: .invalidCString(argument: "directory"), path: "/p/a-b.json") },
    check: {
      if case .pactFileWriteFailed(let failure) = $0 {
        failure.code == nil && failure.message == "argument 'directory' contains a NUL character"
      } else { false }
    }
  ),
  MappingCase(
    name: "write: other",
    make: { PactError(writeFailure: .mockServerNotFound(port: 1), path: "/p/a-b.json") },
    check: { if case .coreFailure = $0 { true } else { false } }
  ),
  MappingCase(
    name: "encoding: invalidArgument",
    make: { PactError(encodingFailure: .invalidArgument("size -1"), description: "d", location: "request body") },
    check: {
      if case .invalidInteraction(let failure) = $0 {
        failure.interactionDescription == "d" && failure.reason == "request body: size -1"
      } else { false }
    }
  ),
  MappingCase(
    name: "encoding: nonFiniteNumber",
    make: { PactError(encodingFailure: .nonFiniteNumber, description: "d", location: "request body") },
    check: {
      if case .invalidInteraction(let failure) = $0 { failure.reason == "request body: a number is NaN or infinite" } else { false }
    }
  ),
  MappingCase(
    name: "encoding: regexExampleUnavailable",
    make: {
      PactError(
        encodingFailure: .regexExampleUnavailable(pattern: ".+", reason: "core says no"), description: "d",
        location: "response body")
    },
    check: {
      if case .invalidInteraction(let failure) = $0 {
        failure.reason
          == #"response body: the Pact core could not generate an example for regex .+ (it generates examples only for ASCII patterns without '.', \S, \W, \D or negated classes): core says no"#
      } else { false }
    }
  ),
  MappingCase(
    name: "encoding: regexExampleNeedsCore",
    make: {
      PactError(encodingFailure: .regexExampleNeedsCore(pattern: ".+"), description: "d", location: "response body")
    },
    check: {
      if case .invalidInteraction(let failure) = $0 {
        failure.reason == "response body: no example for regex .+: this example source has no Pact core"
      } else { false }
    }
  ),
  MappingCase(
    name: "encoding: notAParameterValue",
    make: {
      PactError(
        encodingFailure: .notAParameterValue("an array cannot be a header value"),
        description: "d",
        location: "request header 'X'"
      )
    },
    check: {
      if case .invalidInteraction(let failure) = $0 {
        failure.reason == "request header 'X': an array cannot be a header value"
      } else { false }
    }
  ),
]

@Test(.timeLimit(.minutes(2)), arguments: mappingCases)
func errorMapping(testCase: MappingCase) {
  let error = testCase.make()
  #expect(testCase.check(error), "mapped to: \(error)")
}

private func decodeMismatches(_ json: String) throws -> [PactError.Mismatch] {
  try MismatchPayload.decode(json: json).map { PactError.Mismatch($0) }
}

@Test(.timeLimit(.minutes(2))) func descriptionListsMismatches() throws {
  let mismatches = try decodeMismatches(
    #"""
    [{"type":"request-mismatch","method":"POST","path":"/users","mismatches":[
      {"type":"BodyMismatch","path":"$.name","expected":"\"Mary\"","actual":"\"Bob\"","mismatch":"Expected 'Mary' to equal 'Bob'"}]},
     {"type":"missing-request","method":"GET","path":"/other"}]
    """#
  )
  #expect(mismatches.count == 2)
  #expect(mismatches[0].kind == .requestMismatch)
  #expect(mismatches[1].kind == .missingRequest)
  #expect(
    mismatches[0].description
      == "request-mismatch POST /users:\n  BodyMismatch at $.name: expected \"Mary\", got \"Bob\" (Expected 'Mary' to equal 'Bob')"
  )
  #expect(mismatches[1].description == "missing-request GET /other")
  let text = PactError.verificationFailed(.init(mismatches: mismatches, bodyError: nil)).description
  #expect(text.contains("request-mismatch POST /users:"))
  #expect(text.contains("missing-request GET /other"))
}

@Test(.timeLimit(.minutes(2))) func emptyVerificationFailureExplainsItself() {
  let text = PactError.verificationFailed(.init(mismatches: [], bodyError: nil)).description
  #expect(text.contains("the mock server reports that not all requests matched, but returned no mismatch details"))
}

@Test(.timeLimit(.minutes(2))) func unknownMismatchKindCountsAsAWrongRequest() throws {
  let unknown = try decodeMismatches(#"[{"type":"something-new","method":"GET","path":"/x"}]"#)
  guard case .unknown("something-new") = unknown.first?.kind else {
    Issue.record("expected an unknown kind, got \(unknown)")
    return
  }
  #expect(Pact.sawWrongRequest(unknown))
  let missing = try decodeMismatches(#"[{"type":"missing-request","method":"GET","path":"/x"}]"#)
  #expect(!Pact.sawWrongRequest(missing))
  #expect(Pact.sawWrongRequest(missing + unknown))
  #expect(!Pact.sawWrongRequest([]))
}

@Test(.timeLimit(.minutes(2))) func verificationFailureNamesTheBodyError() {
  struct BodyFailure: Error {}
  let text = PactError.verificationFailed(.init(mismatches: [], bodyError: BodyFailure())).description
  #expect(text == "the mock server reports that not all requests matched, but returned no mismatch details\nThen the test body threw: BodyFailure()")
}

private let logHint = "see the Pact core log on stderr (PACT_LOG_LEVEL)"

@Test(.timeLimit(.minutes(2))) func startFailureDescriptionNamesTheCauseOnce() {
  let error = PactError.serverStartFailed(
    .init(code: -3, message: "the port could not be bound, or TLS could not be set up"))
  let text = error.description
  #expect(
    text
      == "the mock server could not be started (code -3): the port could not be bound, or TLS could not be set up; "
      + "a macOS test hosted by a sandboxed app needs the entitlements com.apple.security.network.server and "
      + "com.apple.security.network.client, and many parallel runs can run out of open files; \(logHint)")
  #expect(text.components(separatedBy: "could not be started").count == 2)
  #expect(error.errorDescription == text)
}

@Test(.timeLimit(.minutes(2))) func startFailureDescriptionUsesTheCoreReason() {
  let text = PactError.serverStartFailed(
    .init(
      code: -3, message: "the port could not be bound, or TLS could not be set up",
      coreReason: "Address already in use (os error 48)")
  ).description
  #expect(
    text
      == "the mock server could not be started (code -3): Address already in use (os error 48); "
      + "a macOS test hosted by a sandboxed app needs the entitlements com.apple.security.network.server and "
      + "com.apple.security.network.client, and many parallel runs can run out of open files; \(logHint)")
}

@Test(.timeLimit(.minutes(2))) func startFailureDescriptionForAPanic() {
  let text = PactError.serverStartFailed(.init(code: -4, message: "the core panicked")).description
  #expect(
    text
      == "the mock server could not be started (code -4): the core panicked; "
      + "after a panic the Pact core can fail every later start in this process, so the first failing test shows "
      + "the cause; \(logHint)")
}

@Test(.timeLimit(.minutes(2))) func startFailureDescriptionWithoutAHint() {
  let text = PactError.serverStartFailed(.init(code: -1, message: "an invalid pact handle was received")).description
  #expect(
    text
      == "the mock server could not be started (code -1): an invalid pact handle was received; "
      + "see the Pact core log on stderr (PACT_LOG_LEVEL)")
}

@Test(.timeLimit(.minutes(2))) func writeFailureDescriptions() {
  let fromTheCore = PactError.pactFileWriteFailed(
    .init(path: "/p/a-b.json", code: 2, message: "the Pact core reported an I/O error")
  ).description
  #expect(
    fromTheCore
      == "the pact file /p/a-b.json could not be written (code 2): the Pact core reported an I/O error; \(logHint)")
  let notFromTheCore = PactError.pactFileWriteFailed(.init(path: "/p/a-b.json", code: nil, message: "no directory"))
    .description
  #expect(notFromTheCore == "the pact file /p/a-b.json could not be written: no directory")
}

@Test(.timeLimit(.minutes(2))) func caseDescriptionIsThePayloadDescription() {
  let start = PactError.StartFailure(code: -3, message: "m")
  #expect(PactError.serverStartFailed(start).description == start.description)
  let write = PactError.WriteFailure(path: "/p/a-b.json", code: 2, message: "m")
  #expect(PactError.pactFileWriteFailed(write).description == write.description)
  #expect(PactError.invalidPact(.init(reason: "x")).errorDescription == PactError.invalidPact(.init(reason: "x")).description)
  let invalidPact = PactError.InvalidPact(reason: "x")
  #expect(PactError.invalidPact(invalidPact).description == invalidPact.description)
  let invalidInteraction = PactError.InvalidInteraction(interactionDescription: "d", reason: "r")
  #expect(PactError.invalidInteraction(invalidInteraction).description == invalidInteraction.description)
  let verification = PactError.VerificationFailure(mismatches: [], bodyError: nil)
  #expect(PactError.verificationFailed(verification).description == verification.description)
  let core = PactError.CoreFailure(message: "m")
  #expect(PactError.coreFailure(core).description == core.description)
}

@Test(.timeLimit(.minutes(2))) func payloadDescriptionsKeepTheirText() {
  #expect(PactError.InvalidPact(reason: "the consumer name is empty").description == "invalid pact: the consumer name is empty")
  #expect(
    PactError.InvalidInteraction(interactionDescription: "a request", reason: "path: bad").description
      == "invalid interaction 'a request': path: bad")
  #expect(PactError.CoreFailure(message: "boom").description == "the Pact core failed: boom")
}
