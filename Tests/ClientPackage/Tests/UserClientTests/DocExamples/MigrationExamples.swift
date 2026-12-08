import Foundation
import PactSwift
import PactSwiftVerifier
import Testing

// The regions of MIGRATION.md. A region that is a snippet of statements sits in a function that is never called, so
// it is compiled but not run. `MigrationRunTests` runs.

private func migrationPact() {
  // docs: begin migration-pact
  let pact = Pact(
    consumer: "Example-iOS-app",
    provider: "some-api-service",
    directory: pactDirectory,
    transport: .http
  )
  // docs: end migration-pact
  _ = pact
}

private func migrationInteraction() {
  // docs: begin migration-interaction
  let getUsers = Interaction("A request for a list of users")
    .given("users exist", ["first_name": "John", "last_name": "Tester"])
    .withRequest(method: .get, path: "/api/users")
    .willRespondWith(
      status: 200,
      body: [
        "page": .like(1),
        "per_page": .like(20),
        "total": .randomInt(min: 20, max: 500),
        "total_pages": .like(3),
        "data": .eachLike([
          "id": .randomUUID(),
          "first_name": .like("John"),
          "last_name": .like("Tester"),
          "renumeration": .decimalLike(125_000.00),
        ]),
      ]
    )
  // docs: end migration-interaction
  _ = getUsers
}

private func migrationValues() {
  // docs: begin migration-values
  let body: PactValue = [
    "page": .like(1),
    "per_page": .like(20),
    "total": .randomInt(min: 20, max: 500),
    "total_pages": .like(3),
    "data": .eachLike([
      "id": .randomUUID(),
      "first_name": .like("John"),
      "last_name": .like("Tester"),
      "renumeration": .decimalLike(125_000.00),
    ]),
  ]
  // docs: end migration-values
  _ = body
}

private func migrationVerifier() async throws {
  // docs: begin migration-verifier
  // The provider being verified
  let provider = ProviderVerifier.Provider(name: "Your API Service Name", port: 8080)

  // The Pact broker configuration
  let pactBroker = PactBroker(
    url: URL(string: "https://broker.url/")!,
    auth: .token(PactBroker.APIToken("auth-token")),
    providerName: "Your API Service Name"
  )

  // Verification options
  let options = ProviderVerifier.Options(
    provider: provider,
    pactsSource: .broker(pactBroker)
  )

  // Run the provider verification task; it throws a VerificationError when the provider does not honour the pacts
  try await ProviderVerifier().verify(options: options)
  // docs: end migration-verifier
}

private func migrationConsumerVersionSelectors() {
  // docs: begin migration-consumer-version-selectors
  let pactBroker = PactBroker(
    url: URL(string: "https://broker.url/")!,
    auth: .token(PactBroker.APIToken("auth-token")),
    providerName: "Your API Service Name",
    providerBranch: "main",
    consumerVersionSelectors: [.mainBranch(), .deployed(to: "production")],
    publishResults: PactBroker.VerificationResults(providerVersion: "1.2.3")
  )
  // docs: end migration-consumer-version-selectors
  _ = pactBroker
}

private func migrationPactSources() {
  // docs: begin migration-pact-sources
  let pacts = URL(filePath: #filePath)
    .deletingLastPathComponent()
    .appending(path: "Pacts", directoryHint: .isDirectory)
  let options = ProviderVerifier.Options(
    provider: .init(name: "Your API Service Name", port: 8080),
    pactsSource: .directories([pacts])
  )
  // docs: end migration-pact-sources
  _ = options
}

// docs: begin migration-unknown-default
private func kindText(_ mismatch: PactError.Mismatch) -> String {
  switch mismatch.kind {
  case .missingRequest:
    "an expected request never arrived"
  case .requestNotFound:
    "a request arrived that no interaction expects"
  case .requestMismatch:
    "a request matched an interaction by method and path, but not in every part"
  case .unknown(let text):
    "a kind that this version names only as \(text)"
  @unknown default:
    "a kind that this version does not know"
  }
}
// docs: end migration-unknown-default

private let pactDirectory = FileManager.default.temporaryDirectory
  .appending(path: "pactswift-doc-examples-\(UUID().uuidString)", directoryHint: .isDirectory)

@Suite(.timeLimit(.minutes(1)))
struct MigrationRunTests {
  struct UsersClient {
    struct Page: Decodable {
      struct Member: Decodable {
        let firstName: String
        let lastName: String
      }
      let data: [Member]
    }

    let baseURL: URL

    func getUsers() async throws -> [Page.Member] {
      let (data, _) = try await URLSession.shared.data(from: baseURL.appending(path: "api/users"))
      let decoder = JSONDecoder()
      decoder.keyDecodingStrategy = .convertFromSnakeCase
      return try decoder.decode(Page.self, from: data).data
    }
  }

  // docs: begin migration-run
  let getUsers = Interaction("A request for the users of the first page")
    .given("users exist", ["first_name": "John", "last_name": "Tester"])
    .withRequest(method: .get, path: "/api/users")
    .willRespondWith(
      status: 200,
      body: [
        "page": .like(1),
        "data": .eachLike([
          "first_name": .like("John"),
          "last_name": .like("Tester"),
        ]),
      ]
    )

  @Test func getsTheUsers() async throws {
    let pact = Pact(consumer: "Example-iOS-app", provider: "some-api-service", directory: pactDirectory)

    let users = try await pact.run(getUsers) { server in
      try await UsersClient(baseURL: server.baseURL).getUsers()
    }
    #expect(users.first?.firstName == "John")
    #expect(users.first?.lastName == "Tester")
  }
  // docs: end migration-run
}
