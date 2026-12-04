import Foundation
import PactFFI
import PactSwiftVerifier
import Testing

private let forVerification = "/pacts/provider/\(Pacts.providerName)/for-verification"

/// A JSON string or boolean, to compare a selector as the core posts it without its key order.
private enum SelectorValue: Decodable, Equatable {
  case text(String)
  case flag(Bool)

  init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    if let flag = try? container.decode(Bool.self) {
      self = .flag(flag)
    } else {
      self = .text(try container.decode(String.self))
    }
  }
}

/// The body of the request for the pacts to verify, as far as the tests read it.
private struct SentBody: Decodable {
  var consumerVersionSelectors: [[String: SelectorValue]]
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
          withProviderTags: ["test", "unit"],
          url: server.baseURL,
          auth: .token(.init("test-token")),
          providerName: Pacts.providerName,
          providerBranch: "main",
          consumerVersionSelectors: [
            .branch("prod", consumer: "Test-app"),
            .deployed(to: "production", consumer: "Web-app"),
          ],
          includeWIP: WIPPacts(since: day),
          publishResults: .init(providerVersion: "test-998877"))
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
          ["branch": .text("prod"), "consumer": .text("Test-app")],
          ["deployed": .flag(true), "environment": .text("production"), "consumer": .text("Web-app")],
        ])
      for selector in body.consumerVersionSelectors {
        #expect(selector["tag"] == nil)
        #expect(selector["fallbackTag"] == nil)
        #expect(selector["fallbackBranch"] == nil)
        #expect(selector["latest"] == nil)
      }
      #expect(body.includePendingStatus)
      #expect(body.includeWipPactsSince == "2024-12-30")
      #expect(body.providerVersionTags == ["test", "unit"])
      #expect(body.providerVersionBranch == "main")
    }
  }

  /// The core drops a selector it cannot deserialise without an error (pact_verifier selectors.rs); if it dropped
  /// them all it would post an empty list, the broker's default selection, and the run could pass against the wrong
  /// pacts. This test fails in either case.
  @Test
  func everySelectorKindReachesTheBroker() async throws {
    try await verifyAgainstTheBroker(
      { server in
        PactBroker(
          url: server.baseURL, auth: .token(.init("test-token")), providerName: Pacts.providerName,
          providerBranch: "main",
          consumerVersionSelectors: [
            .mainBranch(),
            .branch("feature/login", consumer: "web"),
            .matchingBranch(),
            .deployedOrReleased(),
            .deployed(to: "production"),
            .released(in: "app-store", consumer: "ios"),
          ])
      }
    ) { _, requests in
      let post = try #require(requests.last)
      let body = try JSONDecoder().decode(SentBody.self, from: post.body)
      #expect(
        body.consumerVersionSelectors == [
          ["mainBranch": .flag(true)],
          ["branch": .text("feature/login"), "consumer": .text("web")],
          ["matchingBranch": .flag(true)],
          ["deployedOrReleased": .flag(true)],
          ["deployed": .flag(true), "environment": .text("production")],
          ["released": .flag(true), "environment": .text("app-store"), "consumer": .text("ios")],
        ])
    }
  }

  @Test
  func providerBranchIsSentWithoutPublishing() async throws {
    try await withStubServer(Pacts.publishingBroker(pact: Pacts.user())) { broker in
      try await withStubServer(Pacts.provider()) { provider in
        let source = PactBroker(
          url: broker.baseURL, auth: .token(.init("test-token")), providerName: Pacts.providerName,
          providerBranch: "feature/x", consumerVersionSelectors: [.matchingBranch()])
        let report = try await ProviderVerifier().verify(options: provider.options(.broker(source), providerName: nil))
        #expect(report.passed)

        let requests = await broker.log.requests
        let post = try #require(requests.first { $0.method == "POST" && $0.path.hasSuffix("/for-verification") })
        let body = try JSONDecoder().decode(SentBody.self, from: post.body)
        #expect(body.providerVersionBranch == "feature/x")
        let keys = try JSONDecoder().decode([String: Anything].self, from: post.body).keys
        #expect(!keys.contains("providerVersionTags"))
        #expect(!requests.contains { $0.method == "PUT" })
        #expect(!requests.contains { $0.path == Pacts.verificationResultsPath })
      }
    }
  }

  /// Core 0.5.13 publishes with the publish options' branch and tags, not with those of the broker source, which
  /// only go into the request for the pacts. This test pins that across a core upgrade: if the publish switches to
  /// the source's values, it fails, and the comment in `plan()` must change with it.
  @Test
  func publishUsesThePublishOptionsBranchAndTags() async throws {
    try await withStubServer(Pacts.publishingBroker(pact: Pacts.user())) { broker in
      try await withStubServer(Pacts.provider()) { provider in
        let plan = VerifierPlan(calls: [
          .setProviderInfo(name: Pacts.providerName, scheme: "http", host: "127.0.0.1", port: provider.port, path: nil),
          .brokerSourceWithSelectors(
            url: broker.baseURL.absoluteString, username: nil, password: nil, token: "test-token",
            enablePending: false, includeWIPPactsSince: nil,
            providerTags: ["source-t"], providerBranch: "source-b",
            consumerVersionSelectors: [], consumerVersionTags: []),
          .setVerificationOptions(disableSSLVerification: false, requestTimeoutMilliseconds: 5000),
          .setPublishOptions(
            providerVersion: "1.2.3", buildURL: nil, providerTags: ["publish-t"], providerBranch: "publish-b"),
          .setColouredOutput(false),
        ])
        let outcome = try await VerifierExecutor().execute(plan, application: "BrokerRequestTests", version: "0.0.0")
        #expect(outcome.code == 0)

        let requests = await broker.log.requests
        let post = try #require(requests.first { $0.method == "POST" && $0.path.hasSuffix("/for-verification") })
        let body = try JSONDecoder().decode(SentBody.self, from: post.body)
        #expect(body.providerVersionBranch == "source-b")
        #expect(body.providerVersionTags == ["source-t"])
        #expect(
          requests.filter { $0.method == "PUT" }.map(\.path) == [
            Pacts.providerBranchVersionPath(branch: "publish-b", version: "1.2.3"),
            Pacts.providerVersionTagPath(version: "1.2.3", tag: "publish-t"),
          ])
      }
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
          withProviderTags: ["prod", "ios"], url: broker.baseURL, auth: .token(.init("test-token")),
          providerName: Pacts.providerName, providerBranch: "main", publishResults: .init(providerVersion: "1.2.3"))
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
