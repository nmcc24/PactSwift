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

/// A pact of two interactions: user 1 needs a provider state, user 2 needs none.
private func twoInteractionPact() -> String {
  Pacts.pact(interactions: [
    Pacts.Entry(description: "a request for user 1", states: [Pacts.State(name: "state A")], path: "/users/1"),
    Pacts.Entry(description: "a request for user 2", path: "/users/2"),
  ])
}

/// One filter of the two-interaction pact, with the descriptions of the interactions that it leaves, in the order of
/// the pact.
struct FilteredRun: Sendable, CustomTestStringConvertible {
  let name: String
  let filter: ProviderVerifier.Options.FilterPacts
  let verified: [String]

  var testDescription: String { name }
}

private let bothVerified = ["a request for user 1", "a request for user 2"]

/// Filters that leave out one of the two interactions.
private let filtersThatLeaveOneOut: [FilteredRun] = [
  FilteredRun(name: "descriptions", filter: .descriptions(["for user 1"]), verified: ["a request for user 1"]),
  FilteredRun(name: "states", filter: .states(["state A"]), verified: ["a request for user 1"]),
  FilteredRun(name: "noState", filter: .noState, verified: ["a request for user 2"]),
]

/// Filters that leave out no interaction of the pact: the consumer filter drops whole pacts, and these two keep both.
private let filtersThatKeepBoth: [FilteredRun] = [
  FilteredRun(
    name: "descriptions of both", filter: .descriptions(["for user 1", "for user 2"]), verified: bothVerified),
  FilteredRun(name: "the pact's consumer", filter: .consumers([Pacts.consumer]), verified: bothVerified),
]

/// Verifies the two-interaction pact from a stub broker, with a filter, a provider branch and results to publish.
/// Returns the report and the requests the broker saw, and checks that the stub served the pact, so that a missing
/// POST is not just a broker that was never asked.
private func verifyFiltered(
  _ filter: ProviderVerifier.Options.FilterPacts
) async throws -> (report: VerificationReport, requests: [StubRequest]) {
  try await withStubServer(Pacts.publishingBroker(pact: twoInteractionPact())) { broker in
    try await withStubServer(Pacts.provider()) { provider -> (report: VerificationReport, requests: [StubRequest]) in
      let source = PactBroker(
        url: broker.baseURL, auth: .token(.init("test-token")), providerName: Pacts.providerName,
        providerBranch: "main", publishResults: .init(providerVersion: "1.2.3"))
      let report = try await ProviderVerifier().verify(
        options: provider.options(.broker(source), providerName: nil, filter: filter))
      let requests = await broker.log.requests
      #expect(requests.contains { $0.method == "GET" && $0.path == Pacts.consumerVersionPath })
      return (report, requests)
    }
  }
}

/// The line that the core 0.5.14 writes when a pact is not published because only some of its interactions were
/// verified.
private let notPublishedLine =
  "Cannot publish verification for \(Pacts.consumer) as not all interactions have been verified (1 of 2 were verified)"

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
          includeWIP: PactBroker.WIPPacts(since: day),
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

  @Test
  func brokerWithoutAuthSendsNoAuthorizationHeader() async throws {
    try await verifyAgainstTheBroker(
      { server in PactBroker(url: server.baseURL, providerName: Pacts.providerName) }
    ) { _, requests in
      #expect(!requests.isEmpty)
      for request in requests {
        #expect(request.headers["authorization"] == nil)
      }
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

  /// Core 0.5.14 publishes with the publish options' branch and tags, not with those of the broker source, which
  /// only go into the request for the pacts. This test pins that across a core upgrade: if the publish switches to
  /// the source's values, it fails, and the comment in `plan()` must change with it.
  @Test
  func publishUsesThePublishOptionsBranchAndTags() async throws {
    try await withStubServer(Pacts.publishingBroker(pact: Pacts.user())) { broker in
      try await withStubServer(Pacts.provider()) { provider in
        let plan = VerifierPlan(calls: [
          .setProviderInfo(name: Pacts.providerName, scheme: "http", host: "127.0.0.1", port: provider.port, path: nil),
          .brokerSourceWithSelectors(
            url: broker.baseURL.absoluteString, username: nil, password: nil, token: Redacted("test-token"),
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

  /// The core 0.5.14 publishes the result of a pact only when every interaction of it was verified. A filter that
  /// leaves one out gets no POST of the result, and no PUT of the provider branch either, which the core does inside
  /// the same publish step. The core writes a warning into the output instead. Pact core 0.5.13 published such a
  /// run's result as if it had verified the whole pact. If a later core changes the rule, this test fails and the
  /// documentation of `publishResults` and `FilterPacts` changes with it.
  @Test(arguments: filtersThatLeaveOneOut)
  func aFilteredVerificationPublishesNothing(_ run: FilteredRun) async throws {
    let (report, requests) = try await verifyFiltered(run.filter)
    #expect(report.passed)
    #expect(report.interactions.map(\.description) == run.verified)
    #expect(!requests.contains { $0.path == Pacts.verificationResultsPath })
    #expect(!requests.contains { $0.method == "PUT" })
    #expect(report.output.contains(notPublishedLine), "the output was: \(report.output)")
  }

  /// The control of the test above: a filter that keeps both interactions, or one that only picks the pact's
  /// consumer, still publishes, once, after putting the provider version on its branch. Without it the test above
  /// could not tell a filter that is respected from a core that never publishes with a filter.
  @Test(arguments: filtersThatKeepBoth)
  func aFilterThatKeepsEveryInteractionStillPublishes(_ run: FilteredRun) async throws {
    let (report, requests) = try await verifyFiltered(run.filter)
    #expect(report.passed)
    #expect(report.interactions.map(\.description).sorted() == run.verified)
    #expect(requests.filter { $0.method == "POST" && $0.path == Pacts.verificationResultsPath }.count == 1)
    #expect(
      requests.filter { $0.method == "PUT" }.map(\.path) == [
        Pacts.providerBranchVersionPath(branch: "main", version: "1.2.3")
      ])
    #expect(!report.output.contains("Cannot publish verification"), "the output was: \(report.output)")
  }
}
