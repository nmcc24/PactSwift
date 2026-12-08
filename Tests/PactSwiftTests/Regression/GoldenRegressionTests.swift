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

  // 1.x (PactBuilderTests.testPact_FailsMatcher_InvalidRegex) failed while encoding the pact when a regex example
  // did not contain a match of its pattern. 2.0 checks every regex matcher with the Pact core before the mock server
  // starts, as a whole-value match, and throws invalidInteraction naming the place.

  /// The reason of the `invalidInteraction` that `run` throws before the body runs.
  private func regexRejection(_ body: PactValue) async throws -> String? {
    let interaction = Interaction("a request with a regex")
      .withRequest(method: .post, path: "/regex", headers: ["Content-Type": "application/json"], body: body)
      .willRespondWith(status: 200)
    return try await withTemporaryDirectory { directory in
      let error = await thrownPactError {
        try await makePact(directory).run(interaction) { _ in Issue.record("the body ran") }
      }
      #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path))
      guard case .invalidInteraction(let failure)? = error else {
        Issue.record("expected invalidInteraction, got \(String(describing: error))")
        return nil
      }
      let description = failure.interactionDescription
      let reason = failure.reason
      #expect(description == "a request with a regex")
      return reason
    }
  }

  @Test func regexExampleNotMatchingItsPattern() async throws {
    let reason = try await regexRejection(["data": .regex(#"\{3}-\w+$"#, example: "foo")])
    #expect(
      reason
        == #"request body: regex(_:example:): the example 'foo' does not match the pattern '\{3}-\w+$'; the Pact core matches the whole value"#
    )
  }

  @Test func unparsableRegex() async throws {
    let reason = try await regexRejection(["data": .regex("(", example: "a")])
    #expect(
      reason?.hasPrefix(
        "request body: regex(_:example:): the pattern '(' is not valid in the Pact core: '(' is not a valid regular expression"
      ) == true, "\(String(describing: reason))")
  }

  // MARK: - The wire of oneOf with integers

  /// A regex on a number matches its text, so the string "1" matches `oneOf([1, 2])` (expected-diffs.json, N1-oneOf-integer-regex).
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
