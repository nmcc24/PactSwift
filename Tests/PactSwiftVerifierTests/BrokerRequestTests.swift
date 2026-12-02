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
}
