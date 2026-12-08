import Foundation
import PactSwift
import PactSwiftVerifier
import Testing
import UserClient
import UsersProvider

/// A pact written by PactSwift, published to a real Pact Broker, verified from the broker with the results published
/// back, and the results read from the broker's matrix. Scripts/broker-check starts the broker and runs this.
// Serialized: the broker's SQLite database is locked by a second writer, which answers 500 to the first PUT.
@Suite(.serialized, .timeLimit(.minutes(3))) struct BrokerRoundTripTests {
  /// Names that are unique to a run: the broker keeps what it is given, and the container may be reused by hand.
  private struct Names {
    let consumer: String
    let provider: String
    let version: String
    let branch: String
    let environment: String

    init() {
      let run = String(UUID().uuidString.prefix(8)).lowercased()
      consumer = "user-client-\(run)"
      provider = "users-\(run)"
      version = "rt-\(run)"
      branch = "rt-\(run)"
      environment = "production-\(run)"
    }
  }

  @Test func brokerVerifiesAndPublishes() async throws {
    let config = try BrokerConfig.fromEnvironment()
    let broker = BrokerAPI(config: config)
    let names = Names()

    // 1 and 2: the consumer writes the pact, and it is published on its branch.
    try await withTemporaryDirectory { directory in
      let file = try await writePact(names, consumer: names.consumer, into: directory)
      try await broker.publishPact(
        file: file, consumer: names.consumer, provider: names.provider, version: names.version)
      try await broker.branch(consumer: names.consumer, version: names.version, branch: names.branch)
    }

    // 3 and 4: the provider at release v1 verifies what the broker holds for the branch, and the result is published.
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

  /// A consumer as 1.x left it migrates: its version is published and tagged, and no branch selector finds it. The
  /// version is then put on branch `main`, which becomes the consumer's main branch, and deployed, and each of
  /// `.mainBranch`, `.branch("main")`, `.matchingBranch`, `.deployed` and `.deployedOrReleased` finds it. Each
  /// selector runs alone and without published results: one combined run would not prove that each selector
  /// matched, because the broker merges identical pacts that several selectors select. The default selection, with
  /// no selectors, finds both consumers, so it finds 4 interactions. A second consumer is never migrated,
  /// and none of the five selectors finds it.
  @Test func migratedConsumerIsSelected() async throws {
    let config = try BrokerConfig.fromEnvironment()
    let broker = BrokerAPI(config: config)
    let names = Names()
    let migrating = names.consumer
    let unmigrated = "\(names.consumer)-unmigrated"

    try await withTemporaryDirectory { directory in
      for (consumer, version) in [(migrating, names.version), (unmigrated, "\(names.version)-unmigrated")] {
        let file = try await writePact(names, consumer: consumer, into: directory)
        try await broker.publishPact(file: file, consumer: consumer, provider: names.provider, version: version)
        try await broker.tag(consumer: consumer, version: version, tag: "main")
      }
    }
    let environment = try await broker.createEnvironment(name: names.environment)

    func selectors(of consumer: String) -> [PactBroker.ConsumerVersionSelector] {
      [
        .mainBranch(consumer: consumer),
        .branch("main", consumer: consumer),
        .matchingBranch(consumer: consumer),
        .deployed(to: names.environment, consumer: consumer),
        .deployedOrReleased(consumer: consumer),
      ]
    }

    try await withProvider(release: .v1) { server in
      func verification(_ selectors: [PactBroker.ConsumerVersionSelector]) -> ProviderVerifier.Options {
        options(for: server, names: names, config: config, selectors: selectors, providerBranch: "main")
      }

      /// The run finds no pact: the report carries the core's text for it, not the broker's.
      func expectNoPacts(_ selector: PactBroker.ConsumerVersionSelector) async throws {
        let error = await failure(of: verification([selector]))
        guard case .verificationFailed(let report) = try #require(error) else {
          Issue.record("expected verificationFailed, got \(String(describing: error))")
          return
        }
        #expect(report.interactions.isEmpty)
        let text = "No pacts found for provider '\(names.provider)' matching the given consumer version selectors"
        #expect(report.sourceFailures.contains { $0.contains(text) })
      }

      /// Each pact has two interactions, so a selector scoped to one consumer finds 2, and the default selection, which
      /// finds both consumers, finds 4.
      func expectPacts(_ selectors: [PactBroker.ConsumerVersionSelector], interactions: Int) async throws {
        let report = try await ProviderVerifier().verify(options: verification(selectors))
        #expect(report.passed)
        #expect(report.interactions.count == interactions)
      }

      // Before: published and tagged only. No selector finds the consumer, and the default selection does.
      for selector in selectors(of: migrating) { try await expectNoPacts(selector) }
      try await expectPacts([], interactions: 4)

      // The migration: the version is put on a branch, the branch is the main branch, and the version is deployed.
      try await broker.branch(consumer: migrating, version: names.version, branch: "main")
      try await broker.setMainBranch(consumer: migrating, branch: "main")
      try await broker.recordDeployment(consumer: migrating, version: names.version, environmentUUID: environment)

      // After: each selector finds the consumer, and the consumer that did not migrate is still found by none.
      for selector in selectors(of: migrating) { try await expectPacts([selector], interactions: 2) }
      for selector in selectors(of: unmigrated) { try await expectNoPacts(selector) }
    }
  }

  private func options(
    for server: HTTPServer, names: Names, config: BrokerConfig, providerVersion: String
  ) -> ProviderVerifier.Options {
    options(
      for: server, names: names, config: config,
      selectors: [.branch(names.branch, consumer: names.consumer)], providerBranch: "main",
      publishResults: .init(
        providerVersion: providerVersion, buildURL: URL(string: "https://ci.example/broker-check")))
  }

  private func options(
    for server: HTTPServer, names: Names, config: BrokerConfig, selectors: [PactBroker.ConsumerVersionSelector],
    providerBranch: String, publishResults: PactBroker.VerificationResults? = nil
  ) -> ProviderVerifier.Options {
    let source = PactBroker(
      url: config.baseURL,
      auth: .auth(.init(username: config.username, password: config.password)),
      providerName: names.provider,
      providerBranch: providerBranch,
      consumerVersionSelectors: selectors,
      publishResults: publishResults)
    return ProviderVerifier.Options(
      provider: .init(name: names.provider, url: server.baseURL, port: server.port),
      pactsSource: .broker(source),
      stateChangeURL: server.baseURL.appending(path: "_pact/provider-states"),
      requestTimeout: .seconds(10)
    )
  }

  /// The consumer side: two of the users contract's interactions, written for `consumer` and the unique provider name.
  private func writePact(_ names: Names, consumer: String, into directory: URL) async throws -> URL {
    let pact = Pact(consumer: consumer, provider: names.provider, directory: directory)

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

    return directory.appending(path: "\(consumer)-\(names.provider).json")
  }
}
