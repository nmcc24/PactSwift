import Foundation
import PactSwift
import Testing

/// Every 1.x golden file, written again with the 2.0 API and run through `Pact.run` against the real Pact core.
/// `Scripts/pact-diff` then compares the files the core wrote with the golden files (see
/// `PACTSWIFT_GOLDEN_OUTPUT` in `Golden.run`).
///
/// Not `.serialized`: every run has its own directories and its own mock server.
@Suite("Golden regression", .timeLimit(.minutes(5)))
struct GoldenRegressionTests {
  @Test(arguments: Golden.all)
  func matchesTheGoldenInteraction(_ golden: Golden.Case) async throws {
    try await Golden.run(golden)
  }

  @Test func everyGoldenFileHasACase() throws {
    // Tests/PactSwiftTests/Regression -> Tests/Fixtures/golden-1x
    let directory = URL(filePath: #filePath)
      .deletingLastPathComponent()
      .appending(path: "../../Fixtures/golden-1x", directoryHint: .isDirectory)
      .standardizedFileURL
    let listed = try FileManager.default.contentsOfDirectory(atPath: directory.path)
      .filter { $0.hasSuffix(".json") }

    #expect(listed.count == 131)
    let files = Golden.all.map { $0.file }
    #expect(files.count == Set(files).count, "a golden file has two cases")
    #expect(Set(files) == Set(listed), "the cases and the golden files differ")

    let counts = Dictionary(uniqueKeysWithValues: Golden.groups.map { ($0.name, $0.cases.count) })
    #expect(
      counts == [
        "plain": 6, "matchers": 34, "generators": 49, "nested": 8, "root": 9, "containers": 10,
        "eachKeyLike": 4, "nonString": 5, "scenarios": 5, "contract": 1,
      ])

    let interactions = Golden.all.flatMap { $0.exchanges }
    #expect(interactions.count == 149)
    let singles = Golden.groups.filter { $0.name != "scenarios" && $0.name != "contract" }.flatMap { $0.cases }
    #expect(singles.count == 125)
    #expect(singles.allSatisfy { $0.exchanges.count == 1 })
    #expect(Golden.scenarioCases.flatMap { $0.exchanges }.count == 13)
    #expect(Golden.contractCases.flatMap { $0.exchanges }.count == 11)
  }

  // MARK: - A regex whose example does not match

  // 1.x (PactBuilderTests.testPact_FailsMatcher_InvalidRegex) put a regex whose example does not match its
  // pattern into a response body, and failed while encoding the pact. 2.0 does not compare the example with
  // the pattern when it builds the pact. The same matcher in a request is checked when the request arrives:
  // the core either refuses the pattern, or reports a BodyMismatch at the matcher.

  /// Prints which of the two outcomes happened, so that the test log records it.
  private func expectRegexRefused(_ body: PactValue, sending text: String, name: String) async throws {
    let interaction = Interaction("a request with a regex")
      .withRequest(method: .post, path: "/regex", headers: ["Content-Type": "application/json"], body: body)
      .willRespondWith(status: 200)
    try await withTemporaryDirectory { directory in
      let error = await thrownPactError {
        try await makePact(directory).run(interaction) { server in
          _ = try await call(
            server, "/regex", method: "POST", headers: ["Content-Type": "application/json"], body: text)
        }
      }
      switch error {
      case .invalidInteraction?:
        print("\(name): the core refused the pattern (invalidInteraction)")
      case .verificationFailed(let mismatches, nil)?:
        print("\(name): the request did not match (verificationFailed)")
        let details = mismatches.flatMap { $0.details }
        #expect(
          details.contains { $0.type == "BodyMismatch" && $0.path == "$.data" },
          "expected a BodyMismatch at $.data, got \(mismatches)")
      default:
        Issue.record("expected invalidInteraction or verificationFailed, got \(String(describing: error))")
      }
      #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path))
    }
  }

  @Test func regexExampleNotMatchingItsPattern() async throws {
    let body: PactValue = ["data": .regex(#"\{3}-\w+$"#, example: "foo")]
    try await expectRegexRefused(body, sending: #"{"data":"foo"}"#, name: "regexExampleNotMatchingItsPattern")
  }

  @Test func unparsableRegex() async throws {
    let body: PactValue = ["data": .regex("(", example: "a")]
    try await expectRegexRefused(body, sending: #"{"data":"a"}"#, name: "unparsableRegex")
  }

  // MARK: - The wire of oneOf with integers

  /// A regex on a number matches its text, so the string "1" matches `oneOf([1, 2])` (finding 8, note N1).
  @Test func oneOfIntegerMatchesItsTextAsAString() async throws {
    let found = Golden.all.first(where: { $0.file == "oneOfInt-body.json" })
    let golden = try #require(found)
    let interactions = golden.exchanges.map { $0.interaction }
    try await withTemporaryDirectory { directory in
      try await makePact(directory, consumer: golden.consumer, provider: golden.provider)
        .run(interactions) { server in
          let reply = try await call(
            server, "/golden/oneOfInt", method: "POST",
            headers: ["Content-Type": "application/json"], body: #"{"value":"1"}"#)
          #expect(reply.status == 200)
        }
    }
  }
}
