import Foundation
import PactSwift
import PactSwiftVerifier
import Testing
import UserClient
import UsersProvider

/// A pact written by PactSwift, published to a real Pact Broker, verified from the broker with the results published
/// back, and the results read from the broker's matrix. Scripts/broker-check starts the broker and runs this.
@Suite(.timeLimit(.minutes(3))) struct BrokerRoundTripTests {
  /// Names that are unique to a run: the broker keeps what it is given, and the container may be reused by hand.
  private struct Names {
    let consumer: String
    let provider: String
    let version: String
    let tag: String

    init() {
      let run = String(UUID().uuidString.prefix(8)).lowercased()
      consumer = "user-client-\(run)"
      provider = "users-\(run)"
      version = "rt-\(run)"
      tag = "rt-\(run)"
    }
  }

  @Test func brokerVerifiesAndPublishes() async throws {
    let config = try BrokerConfig.fromEnvironment()
    let broker = BrokerAPI(config: config)
    let names = Names()

    // 1 and 2: the consumer writes the pact, and it is published and tagged.
    try await withTemporaryDirectory { directory in
      let file = try await writePact(names, into: directory)
      try await broker.publishPact(
        file: file, consumer: names.consumer, provider: names.provider, version: names.version)
      try await broker.tag(consumer: names.consumer, version: names.version, tag: names.tag)
    }

    // 3 and 4: the provider at release v1 verifies what the broker holds for the tag, and the result is published.
    try await withProvider(release: .v1) { server in
      let report = try await ProviderVerifier().verify(
        options: options(for: server, names: names, config: config, providerVersion: "pv-1"))
      #expect(report.passed)
      #expect(report.interactions.count == 2)
      #expect(report.interactions.allSatisfy { $0.passed })
    }
    let good = try await broker.matrix(
      consumer: names.consumer, version: names.version, provider: names.provider, providerVersion: "pv-1")
    #expect(good.count == 1)
    #expect(good.first?.verificationResult?.success == true)

    // 5: release v2 renames a key the consumer reads. The verification fails, and the failure is published.
    try await withProvider(release: .v2) { server in
      let error = await failure(of: options(for: server, names: names, config: config, providerVersion: "pv-2"))
      guard case .verificationFailed(let report) = try #require(error) else {
        Issue.record("expected verificationFailed, got \(String(describing: error))")
        return
      }
      #expect(!report.passed)
      #expect(
        Set(report.interactions.filter { !$0.passed }.map(\.description))
          == ["a request for a user", "a request for all users"])
    }
    let bad = try await broker.matrix(
      consumer: names.consumer, version: names.version, provider: names.provider, providerVersion: "pv-2")
    #expect(bad.count == 1)
    #expect(bad.first?.verificationResult?.success == false)
  }

  private func options(
    for server: HTTPServer, names: Names, config: BrokerConfig, providerVersion: String
  ) -> ProviderVerifier.Options {
    let source = PactBroker(
      url: config.baseURL,
      auth: .auth(.init(username: config.username, password: config.password)),
      providerName: names.provider,
      consumerTags: [VersionSelector(tag: names.tag, consumer: names.consumer)],
      publishResults: .init(
        providerVersion: providerVersion, providerBranch: "main",
        buildURL: URL(string: "https://ci.example/broker-check")))
    return ProviderVerifier.Options(
      provider: .init(name: names.provider, url: server.baseURL, port: Int(server.port)),
      pactsSource: .broker(source),
      stateChangeURL: server.baseURL.appending(path: "_pact/provider-states"),
      requestTimeout: .seconds(10)
    )
  }

  /// The consumer side: two of the users contract's interactions, written with the unique names.
  private func writePact(_ names: Names, into directory: URL) async throws -> URL {
    let pact = Pact(
      consumer: names.consumer, provider: names.provider, writer: PactFileWriter(mode: .merge),
      directory: directory)

    let mary = Interaction("a request for a user")
      .given("a user exists", ["name": "Mary"])
      .withRequest(method: .get, path: .fromProviderState("/users/${id}", example: "/users/1"))
      .willRespondWith(
        status: 200,
        headers: ["Content-Type": "application/json"],
        body: ["id": .integerLike(1), "name": .like("Mary")]
      )
    let user = try await pact.run(mary) { server in
      try await UsersAPI(baseURL: server.baseURL).user(id: 1)
    }
    #expect(user.name == "Mary")

    let everyone = Interaction("a request for all users")
      .given("two users exist")
      .withRequest(method: .get, path: "/users")
      .willRespondWith(
        status: 200,
        headers: ["Content-Type": "application/json"],
        body: .eachLike(["id": .integerLike(1), "name": .like("Mary")], min: 1)
      )
    let users = try await pact.run(everyone) { server in
      try await UsersAPI(baseURL: server.baseURL).users()
    }
    #expect(users.count == 1)

    return directory.appending(path: "\(names.consumer)-\(names.provider).json")
  }
}
