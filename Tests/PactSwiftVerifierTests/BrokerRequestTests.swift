import Foundation
import PactSwiftVerifier
import Testing

private let forVerification = "/pacts/provider/\(Pacts.providerName)/for-verification"

/// A consumer version selector as the core posts it to the broker.
private struct SentSelector: Decodable, Equatable {
  var tag: String
  var fallbackTag: String?
  var latest: Bool
  var consumer: String?
}

/// The body of the request for the pacts to verify, as far as the tests read it.
private struct SentBody: Decodable {
  var consumerVersionSelectors: [SentSelector]
  var includePendingStatus: Bool
  var includeWipPactsSince: String?
  var providerVersionTags: [String]?
  var providerVersionBranch: String?
}

/// Reads the keys of a JSON object and ignores the values.
private struct Anything: Decodable {
  init(from decoder: any Decoder) throws {}
}

/// The body of the verification result the core posts, as far as the tests read it.
private struct PublishedResult: Decodable {
  var success: Bool
  var providerApplicationVersion: String
  var buildUrl: String?
}

/// The one verification result the broker received: its decoded body and the names of its keys.
private func publishedResult(at broker: StubServer) async throws -> (result: PublishedResult, keys: Set<String>) {
  let posts = await broker.log.requests.filter {
    $0.method == "POST" && $0.path == Pacts.verificationResultsPath
  }
  let post = try #require(posts.first)
  #expect(posts.count == 1)
  let keys = try JSONDecoder().decode([String: Anything].self, from: post.body).keys
  return (try JSONDecoder().decode(PublishedResult.self, from: post.body), Set(keys))
}

/// The stub broker has no pacts, so every verification fails with the same source failure.
private func verifyAgainstTheBroker(
  _ broker: @Sendable (StubServer) -> PactBroker,
  _ body: (StubServer, [StubRequest]) async throws -> Void
) async throws {
  try await withStubServer(Pacts.broker()) { server in
    let options = server.options(.broker(broker(server)), providerName: nil)
    let error = try #require(await failure(of: options))
    let report = try #require(error.failedReport)
    #expect(report.interactions.isEmpty)
    #expect(report.sourceFailures.count == 1)
    #expect(
      report.sourceFailures.first?.hasPrefix(
        "Failed to load pact: No pacts found for provider '\(Pacts.providerName)'") == true)
    try await body(server, await server.log.requests)
  }
}

@Suite("BrokerRequest", .timeLimit(.minutes(1)))
struct BrokerRequestTests {
  @Test
  func brokerSendsTokenSelectorsPendingAndWIP() async throws {
    let day = try localNoon(2024, 12, 30)
    try await verifyAgainstTheBroker(
      { server in
        PactBroker(
          url: server.baseURL,
          auth: .token(.init("test-token")),
          providerName: Pacts.providerName,
          consumerTags: [
            VersionSelector(tag: "prod", fallbackTag: "main", latest: true, consumer: "Test-app"),
            VersionSelector(tag: "v2.3.5", fallbackTag: "prod", latest: false, consumer: "Web-app"),
          ],
          includeWIP: WIPPacts(since: day),
          publishResults: .init(providerVersion: "test-998877", providerTags: ["test", "unit"], providerBranch: "main"))
      }
    ) { _, requests in
      #expect(
        requests.map { "\($0.method) \($0.path)" } == ["GET /", "GET \(forVerification)", "POST \(forVerification)"])
      for request in requests {
        #expect(request.headers["authorization"] == "Bearer test-token")
      }

      let post = try #require(requests.last)
      #expect(post.headers["content-type"]?.contains("application/json") == true)
      let body = try JSONDecoder().decode(SentBody.self, from: post.body)
      #expect(
        body.consumerVersionSelectors == [
          SentSelector(tag: "prod", fallbackTag: "main", latest: true, consumer: "Test-app"),
          SentSelector(tag: "v2.3.5", fallbackTag: "prod", latest: false, consumer: "Web-app"),
        ])
      #expect(body.includePendingStatus)
      #expect(body.includeWipPactsSince == "2024-12-30")
      #expect(body.providerVersionTags == ["test", "unit"])
      #expect(body.providerVersionBranch == "main")
    }
  }

  @Test
  func brokerSendsBasicAuth() async throws {
    try await verifyAgainstTheBroker(
      { server in
        PactBroker(
          url: server.baseURL, auth: .auth(.init(username: "test-user", password: "test-pass")),
          providerName: Pacts.providerName)
      }
    ) { _, requests in
      #expect(
        requests.map { "\($0.method) \($0.path)" } == ["GET /", "GET \(forVerification)", "POST \(forVerification)"])
      let expected = "Basic " + Data("test-user:test-pass".utf8).base64EncodedString()
      for request in requests {
        #expect(request.headers["authorization"] == expected)
      }

      let post = try #require(requests.last)
      let keys = try JSONDecoder().decode([String: Anything].self, from: post.body).keys
      #expect(Set(keys) == ["includePendingStatus", "consumerVersionSelectors"])
      let body = try JSONDecoder().decode(SentBody.self, from: post.body)
      #expect(!body.includePendingStatus)
      #expect(body.consumerVersionSelectors.isEmpty)
    }
  }

  @Test
  func publishesTheVerificationResult() async throws {
    let buildURL = try #require(URL(string: "https://ci.example/run/1"))
    try await withStubServer(Pacts.publishingBroker(pact: Pacts.user())) { broker in
      try await withStubServer(Pacts.provider()) { provider in
        let source = PactBroker(
          url: broker.baseURL, auth: .token(.init("test-token")), providerName: Pacts.providerName,
          publishResults: .init(providerVersion: "1.2.3", buildURL: buildURL))
        let report = try await ProviderVerifier().verify(options: provider.options(.broker(source), providerName: nil))
        #expect(report.passed)
        #expect(report.interactions.count == 1)

        let (result, keys) = try await publishedResult(at: broker)
        #expect(result.success)
        #expect(result.providerApplicationVersion == "1.2.3")
        #expect(result.buildUrl == "https://ci.example/run/1")
        #expect(
          keys.isSuperset(
            of: ["success", "providerApplicationVersion", "buildUrl", "testResults", "verifiedBy"]))
        let post = try #require(await broker.log.requests.last)
        #expect(post.method == "POST")
        #expect(post.headers["authorization"] == "Bearer test-token")
      }
    }
  }

  @Test
  func publishesAFailedVerification() async throws {
    try await withStubServer(Pacts.publishingBroker(pact: Pacts.user())) { broker in
      try await withStubServer(Pacts.provider(status: 500, body: #"{"error": "broken"}"#)) { provider in
        let source = PactBroker(
          url: broker.baseURL, auth: .token(.init("test-token")), providerName: Pacts.providerName,
          publishResults: .init(providerVersion: "1.2.4"))
        let error = try #require(await failure(of: provider.options(.broker(source), providerName: nil)))
        let report = try #require(error.failedReport)
        #expect(!report.passed)

        let (result, _) = try await publishedResult(at: broker)
        #expect(!result.success)
        #expect(result.providerApplicationVersion == "1.2.4")
      }
    }
  }

  @Test
  func publishesTheProviderBranchAndTags() async throws {
    try await withStubServer(Pacts.publishingBroker(pact: Pacts.user())) { broker in
      try await withStubServer(Pacts.provider()) { provider in
        let source = PactBroker(
          url: broker.baseURL, auth: .token(.init("test-token")), providerName: Pacts.providerName,
          publishResults: .init(providerVersion: "1.2.3", providerTags: ["prod", "ios"], providerBranch: "main"))
        let report = try await ProviderVerifier().verify(options: provider.options(.broker(source), providerName: nil))
        #expect(report.passed)

        let requests = await broker.log.requests
        let puts = requests.filter { $0.method == "PUT" }
        #expect(
          puts.map(\.path) == [
            Pacts.providerBranchVersionPath(branch: "main", version: "1.2.3"),
            Pacts.providerVersionTagPath(version: "1.2.3", tag: "prod"),
            Pacts.providerVersionTagPath(version: "1.2.3", tag: "ios"),
          ])
        for put in puts {
          #expect(put.headers["authorization"] == "Bearer test-token")
        }
        // The version is on its branch and tagged before the result that names it is posted.
        let last = try #require(requests.last)
        #expect("\(last.method) \(last.path)" == "POST \(Pacts.verificationResultsPath)")
        let (result, keys) = try await publishedResult(at: broker)
        #expect(result.providerApplicationVersion == "1.2.3")
        // The core sends the branch and the tags only in the PUTs above, not in the result.
        #expect(
          keys.isDisjoint(with: ["providerVersionBranch", "providerBranch", "branch", "tags", "providerVersionTags"]))
      }
    }
  }

  @Test
  func publishesNothingWithoutPublishResults() async throws {
    try await withStubServer(Pacts.publishingBroker(pact: Pacts.user())) { broker in
      try await withStubServer(Pacts.provider()) { provider in
        let source = PactBroker(
          url: broker.baseURL, auth: .token(.init("test-token")), providerName: Pacts.providerName)
        let report = try await ProviderVerifier().verify(options: provider.options(.broker(source), providerName: nil))
        #expect(report.passed)
        let requests = await broker.log.requests
        // The stub served the pact, so "no POST" is not just a broker that was never asked.
        #expect(report.interactions.count == 1)
        #expect(requests.contains { $0.method == "GET" && $0.path == Pacts.consumerVersionPath })
        #expect(!requests.contains { $0.path == Pacts.verificationResultsPath })
        #expect(!requests.contains { $0.method == "PUT" })
      }
    }
  }

  /// This test fixes the behaviour that `PactBroker`'s documentation states for `verificationResults`: the core
  /// only logs a refused publish, so the verification still passes and the report shows no failure. Recorded with the
  /// stub broker on a Mac: without a branch or tags the core sends one POST, and a 404 there is only logged. A 5xx is
  /// retried (8 POSTs over about two minutes) before it too is only logged, so the stub answers 404. If a core upgrade
  /// changes this, change the note in `PactBroker.init` with this test.
  @Test
  func aRefusedPublishDoesNotFailTheVerification() async throws {
    try await withStubServer(Pacts.publishingBroker(pact: Pacts.user(), resultsStatus: 404)) { broker in
      try await withStubServer(Pacts.provider()) { provider in
        let source = PactBroker(
          url: broker.baseURL, auth: .token(.init("test-token")), providerName: Pacts.providerName,
          publishResults: .init(providerVersion: "1.2.3"))
        let report = try await ProviderVerifier().verify(options: provider.options(.broker(source), providerName: nil))
        #expect(report.passed)
        #expect(report.interactions.count == 1)
        #expect(report.sourceFailures.isEmpty)

        let posts = await broker.log.requests.filter {
          $0.method == "POST" && $0.path == Pacts.verificationResultsPath
        }
        #expect(posts.count == 1)
      }
    }
  }
}
