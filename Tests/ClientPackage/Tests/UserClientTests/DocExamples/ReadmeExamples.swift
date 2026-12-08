import Foundation
import PactSwift
import PactSwiftVerifier
import Testing

// The smaller regions of README.md. A region that is a snippet of statements sits in a function that is never
// called, so it is compiled but not run.

private func pactDirectoryExample() {
  // docs: begin pact-directory
  let pactDirectory = URL(filePath: #filePath)
    .deletingLastPathComponent()
    .appending(path: "Pacts", directoryHint: .isDirectory)
  let pact = Pact(consumer: "my-app", provider: "users", directory: pactDirectory)
  // docs: end pact-directory
  _ = pact
}

private func matchersExample() {
  // docs: begin matchers-example
  let order: PactValue = [
    "id": .randomUUID(),
    "reference": .regex("[A-Z]{3}-[0-9]{4}", example: "ABC-1234"),
    "status": .oneOf(["new", "paid", "shipped"]),
    "note": .includes(["paid"], generate: "Order is paid"),
    "quantity": .integerLike(2),
    "total": .decimalLike(12.5),
    "items": .eachLike(["sku": .like("A-100"), "price": .decimalLike(4.25)], min: 1),
    "createdAt": .randomDateTime(format: "yyyy-MM-dd'T'HH:mm:ssXXX"),
    "customerId": .fromProviderState("${customerId}", example: 100),
    "discount": .matchNull(),
    "labels": .eachKeyLike(["colour": "red"]),
    "express": .randomBool(),
  ]
  let interaction = Interaction("a request for order 17")
    .given("order 17 exists")
    .withRequest(method: .get, path: "/orders/17")
    .willRespondWith(status: 200, headers: ["Content-Type": "application/json"], body: order)
  // docs: end matchers-example
  _ = interaction
}

// docs: begin pact-error-switch
private func explain(_ error: PactError) -> String {
  switch error {
  case .invalidPact(let failure):
    "invalid pact: \(failure.reason)"
  case .invalidInteraction(let failure):
    "invalid interaction '\(failure.interactionDescription)': \(failure.reason)"
  case .serverStartFailed(let failure):
    "the mock server did not start (\(failure.code)): \(failure.message)"
  case .verificationFailed(let failure):
    "\(failure.mismatches.count) mismatches; the body threw \(failure.bodyError.map { "\($0)" } ?? "nothing")"
  case .pactFileWriteFailed(let failure):
    "the pact file \(failure.path) was not written: \(failure.message)"
  case .coreFailure(let failure):
    "the Pact core failed: \(failure.message)"
  @unknown default:
    "a failure that this version does not know: \(error)"
  }
}
// docs: end pact-error-switch

private func brokerExample() {
  // docs: begin verifier-broker
  let broker = PactBroker(
    url: URL(string: "https://broker.example.com")!,
    auth: .token(PactBroker.APIToken("a-broker-token")),
    providerName: "Users API",
    providerBranch: "main",
    consumerVersionSelectors: [.mainBranch(), .matchingBranch(), .deployedOrReleased()],
    publishResults: PactBroker.VerificationResults(providerVersion: "1.2.3")
  )
  let options = ProviderVerifier.Options(
    provider: .init(name: "Users API", url: URL(string: "http://127.0.0.1:8080")!),
    pactsSource: .broker(broker)
  )
  // docs: end verifier-broker
  _ = options
}

private let pactDirectory = FileManager.default.temporaryDirectory
  .appending(path: "pactswift-doc-examples-\(UUID().uuidString)", directoryHint: .isDirectory)

@Suite(.timeLimit(.minutes(1)))
struct ReadmeHTTPSTests {
  // docs: begin https-trust
  @Test func fetchesAUserOverHTTPS() async throws {
    let interaction = Interaction("a request for user 3")
      .given("user 3 exists")
      .withRequest(method: .get, path: "/users/3")
      .willRespondWith(status: 200, headers: ["Content-Type": "application/json"], body: ["id": .integerLike(3)])
    let pact = Pact(consumer: "my-app", provider: "users", directory: pactDirectory, transport: .https)

    try await pact.run(interaction) { server in
      let session = URLSession(
        configuration: .ephemeral,
        delegate: MockServer.TrustDelegate(server: server),
        delegateQueue: nil
      )
      defer { session.finishTasksAndInvalidate() }
      let (_, response) = try await session.data(from: server.baseURL.appending(path: "users/3"))
      #expect((response as? HTTPURLResponse)?.statusCode == 200)
    }
  }
  // docs: end https-trust
}
