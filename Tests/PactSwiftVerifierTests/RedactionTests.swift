import Foundation
import PactSwiftVerifier
import Testing

private let secret = "s3cr3t-Value"

private func dumped(_ value: some Any) -> String {
  var text = ""
  dump(value, to: &text)
  return text
}

/// Every way a value can be printed that a test or a log could use.
private func renderings(of value: some Any) -> [String] {
  [String(describing: value), String(reflecting: value), dumped(value), "\(value)"]
}

@Suite("Redaction", .timeLimit(.minutes(1)))
struct RedactionTests {
  @Test
  func simpleAuthPrintsNoPassword() {
    let auth = PactBroker.SimpleAuth(username: "ci-user", password: secret)
    for text in renderings(of: auth) {
      #expect(!text.contains(secret), "\(text)")
      #expect(text.contains("ci-user"), "\(text)")
    }
  }

  @Test
  func apiTokenPrintsNoToken() {
    let token = PactBroker.APIToken(secret)
    for text in renderings(of: token) {
      #expect(!text.contains(secret), "\(text)")
      #expect(text.contains("<redacted>"), "\(text)")
    }
  }

  @Test(arguments: [
    PactBroker.Authentication.auth(.init(username: "ci-user", password: secret)),
    PactBroker.Authentication.token(.init(secret)),
  ])
  func optionsWithABrokerPrintNoSecret(auth: PactBroker.Authentication) throws {
    let broker = PactBroker(url: try #require(URL(string: "https://broker.example.com")), auth: auth, providerName: "P")
    let options = ProviderVerifier.Options(
      provider: .init(name: "P", port: 8080), pactsSource: .broker(broker))
    for text in renderings(of: options) + renderings(of: broker) {
      #expect(!text.contains(secret), "\(text)")
      #expect(text.contains("<redacted>"), "\(text)")
    }
  }

  @Test
  func optionsWithABrokerWithoutAuthenticationPrintNoSecret() throws {
    let broker = PactBroker(url: try #require(URL(string: "https://broker.example.com")), providerName: "P")
    let options = ProviderVerifier.Options(
      provider: .init(name: "P", port: 8080), pactsSource: .broker(broker))
    for text in renderings(of: options) + renderings(of: broker) {
      #expect(!text.contains(secret), "\(text)")
    }
  }

  @Test
  func equalityStillSeesTheSecret() {
    let first = PactBroker.SimpleAuth(username: "ci-user", password: "one")
    let second = PactBroker.SimpleAuth(username: "ci-user", password: "two")
    #expect(first != second)
    #expect(first == PactBroker.SimpleAuth(username: "ci-user", password: "one"))
  }
}
