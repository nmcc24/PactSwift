import Foundation
import PactFFI
import Testing

private func execute(_ calls: [VerifierCall]) async throws(FFIError) -> VerifierOutcome {
  try await VerifierExecutor().execute(VerifierPlan(calls: calls), application: "PactFFITests", version: "0.0.0")
}

/// The provider is on port 1, where nothing listens, so every request the core makes is refused at once.
private let unreachableProvider = VerifierCall.setProviderInfo(
  name: "P", scheme: "http", host: "127.0.0.1", port: 1, path: nil)

@Test(.timeLimit(.minutes(2))) func nulInAFileSourceIsRejected() async {
  do throws(FFIError) {
    _ = try await execute([.addFileSource("a\0b")])
    Issue.record("a NUL in a file source should be rejected")
  } catch {
    #expect(error == .invalidCString(argument: "file"))
  }
}

@Test(.timeLimit(.minutes(2))) func tooManyConsumerFiltersAreRejected() async {
  do throws(FFIError) {
    _ = try await execute([.setConsumerFilters(Array(repeating: "c", count: 65_536))])
    Issue.record("65,536 consumer filters should be rejected")
  } catch {
    #expect(error == .tooManyValues(argument: "consumer_filters", count: 65_536))
  }
}

@Test(.timeLimit(.minutes(2))) func missingPactFileFails() async throws {
  let outcome = try await execute([
    unreachableProvider,
    .addFileSource("/nonexistent/pactswift-\(UUID().uuidString).json"),
    .setColouredOutput(false),
  ])
  #expect(outcome.code != 0)
  #expect(outcome.output != nil)
}

@Test(.timeLimit(.minutes(2))) func emptyArraysAreAccepted() async throws {
  let outcome = try await execute([
    unreachableProvider,
    .brokerSourceWithSelectors(
      url: "http://127.0.0.1:1", username: nil, password: nil, token: nil,
      enablePending: false, includeWIPPactsSince: nil,
      providerTags: [], providerBranch: nil,
      consumerVersionSelectors: [], consumerVersionTags: []),
    .setColouredOutput(false),
  ])
  // Nothing listens at the broker's address, so the run fails; what matters is that the calls were accepted.
  #expect(outcome.code != 0)
}

@Test(.timeLimit(.minutes(2))) func outputHasNoEscapeCodes() async throws {
  let pact = #"""
    {"consumer": {"name": "C"}, "provider": {"name": "P"},
     "interactions": [{"description": "a request", "request": {"method": "GET", "path": "/x"},
                       "response": {"status": 200}}],
     "metadata": {"pactSpecification": {"version": "3.0.0"}}}
    """#
  try await withTemporaryDirectory { directory in
    let file = directory.appending(path: "c-p.json")
    try Data(pact.utf8).write(to: file)
    // Nothing listens on port 1: the core loads the pact, prints the consumer and provider names (which it colours
    // when colour is on) and fails the request.
    let outcome = try await execute([
      unreachableProvider,
      .addFileSource(file.path(percentEncoded: false)),
      .setColouredOutput(false),
    ])
    let output = outcome.output ?? ""
    #expect(outcome.code == 1)
    #expect(output.contains("Verifying a pact between C and P"))
    #expect(!output.contains("\u{1B}["))
  }
}
