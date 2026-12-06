import Foundation
import PactFFI
import PactSwiftVerifier
import Testing

// Reports of the Pact core's verifier, as it wrote them. They are raw strings: `\n` stays two characters.
private enum Documents {
  static let passingRun = #"""
    {"errors":[],"interactionResults":[{"consumer":"VerifierTestConsumer","description":"a request for user 1","duration":"6ms","pending":false,"provider":"VerifierTestProvider","providerStates":[],"result":"OK"}],"notices":[],"output":["\nVerifying a pact between VerifierTestConsumer and VerifierTestProvider","","  a request for user 1 (0s loading, 6ms verification)","    returns a response which","      has status code 200 (OK)","      includes headers","        \"Content-Type\" with value \"application/json\" (OK)","      has a matching body (OK)","",""],"pendingErrors":[],"result":true}
    """#

  static let statusMismatch = #"""
    {"errors":[{"interaction":"Verifying a pact between VerifierTestConsumer and VerifierTestProvider - a request for user 1","mismatch":{"interactionId":"","mismatches":[{"actual":500,"expected":200,"mismatch":"expected 200 but was 500","type":"StatusMismatch"}],"type":"mismatches"}}],"interactionResults":[{"consumer":"VerifierTestConsumer","description":"a request for user 1","duration":"1ms","mismatch":{"interactionId":"","mismatches":[{"actual":500,"expected":200,"mismatch":"expected 200 but was 500","type":"StatusMismatch"}],"type":"mismatches"},"pending":false,"provider":"VerifierTestProvider","providerStates":[],"result":"Error"}],"notices":[],"output":["\nVerifying a pact between VerifierTestConsumer and VerifierTestProvider","","  a request for user 1 (0s loading, 1ms verification)","    returns a response which","      has status code 200 (FAILED)","      includes headers","        \"Content-Type\" with value \"application/json\" (OK)","      has a matching body (OK)","","\nFailures:\n","1) Verifying a pact between VerifierTestConsumer and VerifierTestProvider - a request for user 1","    1.1) has status code 200","           expected 200 but was 500","\nThere were 1 pact failures\n"],"pendingErrors":[],"result":false}
    """#

  static let bodyMismatch = #"""
    {"errors":[{"interaction":"Verifying a pact between VerifierTestConsumer and VerifierTestProvider - a request for user 1","mismatch":{"interactionId":"","mismatches":[{"actual":"\"one\"","expected":"1","mismatch":"Expected 'one' (String) to be an integer","path":"$.id","type":"BodyMismatch"}],"type":"mismatches"}}],"interactionResults":[{"consumer":"VerifierTestConsumer","description":"a request for user 1","duration":"2ms","mismatch":{"interactionId":"","mismatches":[{"actual":"\"one\"","expected":"1","mismatch":"Expected 'one' (String) to be an integer","path":"$.id","type":"BodyMismatch"}],"type":"mismatches"},"pending":false,"provider":"VerifierTestProvider","providerStates":[],"result":"Error"}],"notices":[],"output":["\nVerifying a pact between VerifierTestConsumer and VerifierTestProvider","","  a request for user 1 (0s loading, 2ms verification)","    returns a response which","      has status code 200 (OK)","      includes headers","        \"Content-Type\" with value \"application/json\" (OK)","      has a matching body (FAILED)","","\nFailures:\n","1) Verifying a pact between VerifierTestConsumer and VerifierTestProvider - a request for user 1","    1.1) has a matching body","           $.id -> Expected 'one' (String) to be an integer","\nThere were 1 pact failures\n"],"pendingErrors":[],"result":false}
    """#

  /// A failed pending interaction: the core returns 0 for it, with its mismatch in the interaction.
  static let pendingFailure = statusMismatch
    .replacingOccurrences(of: #""pending":false"#, with: #""pending":true"#)
    .replacingOccurrences(of: #""result":false"#, with: #""result":true"#)

  /// The same, with a `mismatch` of a shape that this code does not know.
  static let pendingFailureWithUnknownMismatch = pendingFailure
    .replacingOccurrences(
      of: #""mismatch":{"interactionId":"","mismatches":[{"actual":500,"expected":200,"mismatch":"expected 200 but was 500","type":"StatusMismatch"}],"type":"mismatches"},"pending""#,
      with: #""mismatch":{"unknown":[1,2]},"pending""#)

  static let brokerWithoutPacts = #"""
    {"errors":[{"interaction":"Failed to load pact","mismatch":{"interactionId":"","message":"No pacts found for provider 'VerifierTestProvider' matching the given consumer version selectors in pact broker 'http://127.0.0.1:9'","type":"error"}}],"interactionResults":[],"notices":[],"output":[""],"pendingErrors":[],"result":false}
    """#

  static let nothingVerified = #"""
    {"errors":[],"interactionResults":[],"notices":[],"output":[""],"pendingErrors":[],"result":true}
    """#
}

private func makeReport(_ json: String?, code: Int32, output: String? = nil) -> VerificationReport {
  VerificationReport(VerifierOutcome(code: code, output: output, json: json))
}

private func linesOf(_ error: ProviderVerifier.VerificationError) -> [String] {
  error.description.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
}

@Suite("VerificationReport", .timeLimit(.minutes(1)))
struct VerificationReportTests {
  @Test
  func decodesAPassingRun() {
    let report = makeReport(Documents.passingRun, code: 0)
    #expect(report.passed)
    #expect(report.interactions.count == 1)
    #expect(report.interactions.first?.description == "a request for user 1")
    #expect(report.interactions.first?.consumer == "VerifierTestConsumer")
    #expect(report.interactions.first?.passed == true)
    #expect(report.interactions.first?.pending == false)
    #expect(report.interactions.first?.mismatches == [])
    #expect(report.sourceFailures.isEmpty)
  }

  @Test
  func anUnknownErrorEntryDoesNotDiscardTheInteractions() {
    // `{"foo": 1}` and a bare string are not errors this code knows. The interaction results still decode.
    let json = Documents.statusMismatch.replacingOccurrences(of: #""errors":["#, with: #""errors":[{"foo":1},"text","#)
    #expect(json != Documents.statusMismatch)
    let report = makeReport(json, code: 1)
    #expect(!report.passed)
    #expect(report.interactions.count == 1)
    #expect(report.interactions.first?.mismatches == ["expected 200 but was 500"])
    #expect(report.sourceFailures.isEmpty)

    // A run that verified nothing keeps failing the guard when every error entry is unknown.
    let nothing = Documents.nothingVerified.replacingOccurrences(of: #""errors":[]"#, with: #""errors":[{"foo":1}]"#)
    #expect(!makeReport(nothing, code: 0).passed)
  }

  @Test
  func decodesAStatusMismatch() {
    // The mismatch has numeric `expected` and `actual`.
    let report = makeReport(Documents.statusMismatch, code: 1)
    #expect(!report.passed)
    #expect(report.interactions.count == 1)
    #expect(report.interactions.first?.passed == false)
    #expect(report.interactions.first?.mismatches == ["expected 200 but was 500"])
    #expect(report.sourceFailures.isEmpty)
  }

  @Test
  func decodesABodyMismatch() {
    // The mismatch has string `expected` and `actual`.
    let report = makeReport(Documents.bodyMismatch, code: 1)
    #expect(!report.passed)
    #expect(report.interactions.first?.passed == false)
    #expect(report.interactions.first?.mismatches == ["$.id -> Expected 'one' (String) to be an integer"])
    #expect(report.sourceFailures.isEmpty)
  }

  @Test
  func decodesASourceFailure() {
    let report = makeReport(Documents.brokerWithoutPacts, code: 1)
    #expect(!report.passed)
    #expect(report.interactions.isEmpty)
    #expect(report.sourceFailures.count == 1)
    #expect(
      report.sourceFailures.first?.hasPrefix("Failed to load pact: No pacts found for provider 'VerifierTestProvider'")
        == true)
  }

  @Test
  func aRunThatVerifiedNothingDidNotPass() {
    let report = makeReport(Documents.nothingVerified, code: 0)
    #expect(!report.passed)
    #expect(report.interactions.isEmpty)
    #expect(report.sourceFailures.isEmpty)
  }

  @Test
  func undecodableJSONDoesNotPass() {
    let report = makeReport(#"{"interactionResults": 5}"#, code: 0)
    #expect(!report.passed)
    #expect(report.interactions.isEmpty)
    #expect(report.sourceFailures.isEmpty)
  }

  @Test
  func malformedJSONFallsBackToTheOutput() {
    let report = makeReport("{not json", code: 1, output: "the verifier said so")
    #expect(!report.passed)
    #expect(report.output == "the verifier said so")
    #expect(report.interactions.isEmpty)
    #expect(report.sourceFailures.isEmpty)
  }

  @Test
  func missingJSONFallsBackToTheOutput() {
    let passing = makeReport(nil, code: 0, output: "all good")
    #expect(!passing.passed)
    #expect(passing.output == "all good")
    let failing = makeReport(nil, code: 1, output: "it failed")
    #expect(!failing.passed)
    #expect(failing.output == "it failed")
  }

  // MARK: - Descriptions

  @Test
  func descriptionListsTheFailedInteraction() {
    let failure = ProviderVerifier.VerificationError.verificationFailed(makeReport(Documents.statusMismatch, code: 1))
    let lines = linesOf(failure)
    #expect(lines.first == "provider verification failed: 1 of 1 interactions failed")
    #expect(lines.dropFirst().first == "- VerifierTestConsumer: a request for user 1: expected 200 but was 500")
  }

  @Test
  func descriptionListsTheSourceFailure() {
    let failure = ProviderVerifier.VerificationError.verificationFailed(makeReport(Documents.brokerWithoutPacts, code: 1))
    let lines = linesOf(failure)
    #expect(lines.first == "provider verification failed: 0 of 0 interactions failed, 1 pact source failed")
    #expect(lines.dropFirst().first?.hasPrefix("- Failed to load pact: No pacts found") == true)
  }

  @Test
  func descriptionOfARunThatVerifiedNothing() {
    let failure = ProviderVerifier.VerificationError.verificationFailed(makeReport(Documents.nothingVerified, code: 0))
    let lines = linesOf(failure)
    #expect(lines.first == "provider verification failed: the Pact core verified no interaction")
    #expect(
      lines.dropFirst().first
        == "Check that the pact sources hold pacts, that Provider(name:) is the provider name in the pacts "
        + "(a directory source verifies only that provider's pacts), and that the filter selects at least one "
        + "interaction.")
  }

  @Test
  func descriptionEndsWithTheVerifierOutput() {
    let failure = ProviderVerifier.VerificationError.verificationFailed(
      makeReport(Documents.statusMismatch, code: 1, output: "line one\nline two"))
    let lines = linesOf(failure)
    #expect(lines.suffix(4) == ["", "Verifier output:", "line one", "line two"])
  }

  @Test
  func descriptionWithoutDetails() {
    let failure = ProviderVerifier.VerificationError.verificationFailed(makeReport(nil, code: 1))
    #expect(
      failure.description
        == "provider verification failed and the Pact core returned no details; "
        + "see the Pact core log on stderr (PACT_LOG_LEVEL)")
  }

  @Test
  func descriptionsOfTheOtherErrors() {
    typealias Failure = ProviderVerifier.VerificationError
    #expect(Failure.invalidOptions(reason: "the port is wrong").description == "invalid verification options: the port is wrong")
    #expect(Failure.coreFailure(.init(code: 2, message: "boom")).description == "the Pact core's verifier failed (code 2): boom")
    #expect(Failure.coreFailure(.init(code: nil, message: "boom")).description == "the Pact core's verifier failed: boom")
    #expect(Failure.cancelled.description == "the verification was cancelled before it started")
    #expect(Failure.cancelled.errorDescription == Failure.cancelled.description)
  }
}

/// What `ProviderVerifier.verdict` throws for an outcome, or nil when it returns a report.
private func thrown(by outcome: VerifierOutcome) -> ProviderVerifier.VerificationError? {
  do throws(ProviderVerifier.VerificationError) {
    _ = try ProviderVerifier.verdict(outcome)
    return nil
  } catch {
    return error
  }
}

@Suite("ProviderVerifier.verdict", .timeLimit(.minutes(1)))
struct VerdictTests {
  @Test
  func anUnreadableSuccessIsACoreFailure() {
    let error = thrown(by: VerifierOutcome(code: 0, output: "out", json: nil))
    guard case .coreFailure(let failure)? = error else {
      Issue.record("expected coreFailure, got \(String(describing: error))")
      return
    }
    #expect(failure.code == 0)
    #expect(failure.message.hasPrefix("the Pact core returned success, but its JSON report could not be read"))
    #expect(failure.message.hasSuffix("follows:\nout"))
  }

  @Test
  func anUndecodableSuccessIsACoreFailure() {
    let error = thrown(by: VerifierOutcome(code: 0, output: nil, json: #"{"interactionResults": 5}"#))
    guard case .coreFailure(let failure)? = error else {
      Issue.record("expected coreFailure, got \(String(describing: error))")
      return
    }
    #expect(failure.code == 0)
    #expect(failure.message.hasPrefix("the Pact core returned success, but its JSON report could not be read"))
    #expect(!failure.message.contains("follows"))
  }

  @Test
  func aPassingRunReturnsItsReport() throws {
    let report = try ProviderVerifier.verdict(VerifierOutcome(code: 0, output: nil, json: Documents.passingRun))
    #expect(report.passed)
    #expect(report.interactions.count == 1)
  }

  @Test(arguments: [Documents.pendingFailure, Documents.pendingFailureWithUnknownMismatch])
  func aFailedPendingInteractionStillReturnsTheReport(json: String) throws {
    let report = try ProviderVerifier.verdict(VerifierOutcome(code: 0, output: nil, json: json))
    #expect(report.passed)
    #expect(report.interactions.count == 1)
    #expect(report.interactions.first?.passed == false)
    #expect(report.interactions.first?.pending == true)
  }

  @Test
  func aRunThatVerifiedNothingFails() {
    let error = thrown(by: VerifierOutcome(code: 0, output: nil, json: Documents.nothingVerified))
    guard case .verificationFailed? = error else {
      Issue.record("expected verificationFailed, got \(String(describing: error))")
      return
    }
  }

  @Test
  func aPanicIsACoreFailure() {
    let error = thrown(by: VerifierOutcome(code: 1, output: nil, json: nil, coreMessage: "panic"))
    guard case .coreFailure(let failure)? = error else {
      Issue.record("expected coreFailure, got \(String(describing: error))")
      return
    }
    #expect(failure.code == 1)
    #expect(failure.message == "panic")
  }

  @Test
  func codeTwoIsACoreFailure() {
    let error = thrown(by: VerifierOutcome(code: 2, output: "x", json: nil))
    guard case .coreFailure(let failure)? = error else {
      Issue.record("expected coreFailure, got \(String(describing: error))")
      return
    }
    #expect(failure.code == 2)
    #expect(failure.message == "x")
  }
}
