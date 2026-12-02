import Foundation
import PactSwiftVerifier
import Testing

private let noInteractionLine = "provider verification failed: the Pact core verified no interaction"

private func path(_ url: URL) -> String { url.path(percentEncoded: false) }

/// The body of a provider state change request.
private struct StateChange: Decodable {
  struct Params: Decodable { var id: Int }
  var action: String
  var state: String
  var params: Params
}

@Suite("Verification", .timeLimit(.minutes(1)))
struct VerificationTests {
  // MARK: - Mismatches

  @Test
  func bodyMismatchNamesThePath() async throws {
    try await withTemporaryDirectory { directory in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: directory)
      try await withStubServer(Pacts.provider(body: #"{"id": "one", "name": "Mary"}"#)) { server in
        let error = await failure(of: server.options(.files([path(file)])))
        let report = try #require(error?.failedReport)
        #expect(report.interactions.first?.mismatches == ["$.id -> Expected 'one' (String) to be an integer"])
      }
    }
  }

  @Test
  func statusMismatchHasNoEscapeCodes() async throws {
    try await withTemporaryDirectory { directory in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: directory)
      try await withStubServer(Pacts.provider(status: 500)) { server in
        let error = try #require(await failure(of: server.options(.files([path(file)]))))
        #expect(!error.description.contains("\u{1B}["))
        let output = error.failedReport?.output ?? ""
        #expect(!output.contains("\u{1B}["))
      }
    }
  }

  // MARK: - Sources

  @Test
  func verifiesADirectory() async throws {
    try await withTemporaryDirectory { directory in
      _ = try Pacts.write(Pacts.user(), named: "user.json", in: directory)
      let other = Pacts.pact(
        provider: "OtherProvider", interactions: [Pacts.Entry(description: "a request for other", path: "/other")])
      _ = try Pacts.write(other, named: "other.json", in: directory)
      try await withStubServer(Pacts.provider()) { server in
        let report = try await ProviderVerifier().verify(options: server.options(.directories([path(directory)])))
        #expect(report.passed)
        #expect(report.interactions.map(\.description) == ["a request for user 1"])
        #expect(await server.requestLines() == ["GET /users/1"])
      }
    }
  }

  @Test
  func verifiesAPactFromAURL() async throws {
    try await withStubServer(Pacts.provider()) { server in
      let url = server.baseURL.appending(path: "pacts/user.json")
      let report = try await ProviderVerifier().verify(options: server.options(.urls([url])))
      #expect(report.passed)
      let lines = await server.requestLines()
      let pactIndex = try #require(lines.firstIndex(of: "GET /pacts/user.json"))
      let userIndex = try #require(lines.firstIndex(of: "GET /users/1"))
      #expect(pactIndex < userIndex)
    }
  }

  @Test
  func missingPactFileIsListed() async throws {
    try await withTemporaryDirectory { directory in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: directory)
      let missing = directory.appending(path: "missing.json")
      try await withStubServer(Pacts.provider()) { server in
        let error = try #require(await failure(of: server.options(.files([path(file), path(missing)]))))
        let report = try #require(error.failedReport)
        #expect(report.interactions.count == 1)
        #expect(report.interactions.first?.passed == true)
        #expect(report.sourceFailures.count == 1)
        #expect(report.sourceFailures.first?.hasPrefix("Failed to load pact") == true)
        #expect(error.firstLine == "provider verification failed: 0 of 1 interactions failed, 1 pact source failed")
      }
    }
  }

  // MARK: - A run that verifies nothing fails

  @Test
  func emptyDirectoryFails() async throws {
    try await withTemporaryDirectory { directory in
      try await withStubServer(Pacts.provider()) { server in
        let error = try #require(await failure(of: server.options(.directories([path(directory)]))))
        let report = try #require(error.failedReport)
        #expect(report.interactions.isEmpty)
        #expect(report.sourceFailures.isEmpty)
        #expect(!report.passed)
        #expect(error.firstLine == noInteractionLine)
      }
    }
  }

  @Test
  func wrongProviderNameFails() async throws {
    try await withTemporaryDirectory { directory in
      _ = try Pacts.write(Pacts.user(), named: "user.json", in: directory)
      try await withStubServer(Pacts.provider()) { server in
        let error = try #require(
          await failure(of: server.options(.directories([path(directory)]), providerName: "Typo")))
        let report = try #require(error.failedReport)
        #expect(report.interactions.isEmpty)
        #expect(report.sourceFailures.isEmpty)
        #expect(!report.passed)
        #expect(error.firstLine == noInteractionLine)
        #expect(await server.requestLines().isEmpty)
      }
    }
  }

  @Test
  func filterThatSelectsNothingFails() async throws {
    try await withTemporaryDirectory { directory in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: directory)
      try await withStubServer(Pacts.provider()) { server in
        let options = server.options(.files([path(file)]), filter: .descriptions(["no such interaction"]))
        let error = try #require(await failure(of: options))
        let report = try #require(error.failedReport)
        #expect(report.interactions.isEmpty)
        #expect(report.sourceFailures.isEmpty)
        #expect(!report.passed)
        #expect(error.firstLine == noInteractionLine)
        #expect(await server.requestLines().isEmpty)
      }
    }
  }

  /// Core 0.5.13 accepts a state filter that is not a valid regular expression, matches no interaction and returns 0,
  /// so the zero-interaction rule is what fails the run.
  @Test
  func invalidStateRegexVerifiesNothing() async throws {
    try await withTemporaryDirectory { directory in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: directory)
      let options = ProviderVerifier.Options(
        provider: .init(name: Pacts.providerName, url: try #require(URL(string: "http://127.0.0.1")) as URL, port: 1),
        pactsSource: .files([path(file)]),
        filter: .states(["("]))
      let error = await failure(of: options)
      let report = try #require(error?.failedReport, "expected verificationFailed, got \(String(describing: error))")
      #expect(report.interactions.isEmpty)
      #expect(!report.passed)
    }
  }

  // MARK: - Provider states and filters

  @Test
  func postsProviderStateChanges() async throws {
    try await withTemporaryDirectory { directory in
      let state = Pacts.State(name: "user 1 exists", paramsJSON: #"{"id": 1}"#)
      let file = try Pacts.write(Pacts.user(states: [state]), named: "user.json", in: directory)
      try await withStubServer(Pacts.provider()) { server in
        let options = server.options(
          .files([path(file)]), stateChangeURL: server.baseURL.appending(path: "provider-states"))
        let report = try await ProviderVerifier().verify(options: options)
        #expect(report.passed)

        let requests = await server.log.requests
        #expect(requests.map { "\($0.method) \($0.path)" } == ["POST /provider-states", "GET /users/1"])
        let change = try #require(requests.first)
        #expect(change.headers["content-type"]?.contains("application/json") == true)
        let body = try JSONDecoder().decode(StateChange.self, from: change.body)
        #expect(body.state == "user 1 exists")
        #expect(body.action == "setup")
        #expect(body.params.id == 1)
        #expect(!requests.contains { $0.text.contains("teardown") })
      }
    }
  }

  private func threeInteractions() -> String {
    Pacts.pact(interactions: [
      Pacts.Entry(
        description: "a request for user 1", states: [Pacts.State(name: "state A")], path: "/users/1"),
      Pacts.Entry(
        description: "a request for user 2", states: [Pacts.State(name: "state B")], path: "/users/2"),
      Pacts.Entry(description: "a request for user 3", path: "/users/3"),
    ])
  }

  @Test
  func filtersByState() async throws {
    try await withTemporaryDirectory { directory in
      let file = try Pacts.write(threeInteractions(), named: "three.json", in: directory)
      try await withStubServer(Pacts.provider()) { server in
        let report = try await ProviderVerifier().verify(
          options: server.options(.files([path(file)]), filter: .states(["state A"])))
        #expect(report.interactions.map(\.description) == ["a request for user 1"])
      }
    }
  }

  @Test
  func filtersByStateAlternation() async throws {
    try await withTemporaryDirectory { directory in
      let file = try Pacts.write(threeInteractions(), named: "three.json", in: directory)
      try await withStubServer(Pacts.provider()) { server in
        let report = try await ProviderVerifier().verify(
          options: server.options(.files([path(file)]), filter: .states(["state A", "state B"])))
        #expect(report.interactions.map(\.description).sorted() == ["a request for user 1", "a request for user 2"])
      }
    }
  }

  @Test
  func filtersByDescriptions() async throws {
    try await withTemporaryDirectory { directory in
      let file = try Pacts.write(threeInteractions(), named: "three.json", in: directory)
      try await withStubServer(Pacts.provider()) { server in
        let report = try await ProviderVerifier().verify(
          options: server.options(.files([path(file)]), filter: .descriptions(["for user 1", "for user 3"])))
        #expect(report.interactions.map(\.description).sorted() == ["a request for user 1", "a request for user 3"])
      }
    }
  }

  @Test
  func filtersByConsumer() async throws {
    try await withTemporaryDirectory { directory in
      _ = try Pacts.write(Pacts.user(consumer: "ConsumerA"), named: "a.json", in: directory)
      let consumerB = Pacts.pact(
        consumer: "ConsumerB", interactions: [Pacts.Entry(description: "a request for user 2", path: "/users/2")])
      _ = try Pacts.write(consumerB, named: "b.json", in: directory)
      try await withStubServer(Pacts.provider()) { server in
        let report = try await ProviderVerifier().verify(
          options: server.options(.directories([path(directory)]), filter: .consumers(["ConsumerA"])))
        #expect(report.interactions.map(\.description) == ["a request for user 1"])
        #expect(report.interactions.first?.consumer == "ConsumerA")
        #expect(await server.requestLines() == ["GET /users/1"])
      }
    }
  }
}
