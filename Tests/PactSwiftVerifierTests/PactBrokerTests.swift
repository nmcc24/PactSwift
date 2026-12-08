import Foundation
import PactFFI
import PactSwiftVerifier
import Testing

private struct NoBrokerCall: Error {}

private func plan(_ broker: PactBroker, port: UInt16 = 1234) throws -> [VerifierCall] {
  try ProviderVerifier.Options(provider: .init(port: port), pactsSource: .broker(broker)).plan().calls
}

/// The `brokerSourceWithSelectors` call of a plan, taken apart.
private struct BrokerSource {
  var url: String
  var username: String?
  var password: String?
  var token: String?
  var enablePending: Bool
  var since: String?
  var providerTags: [String]
  var providerBranch: String?
  var selectors: [String]
}

private func brokerSource(in calls: [VerifierCall]) throws -> BrokerSource {
  for call in calls {
    if case .brokerSourceWithSelectors(
      let url, let username, let password, let token, let enablePending, let since, let providerTags,
      let providerBranch, let selectors, _) = call
    {
      return BrokerSource(
        url: url, username: username, password: password?.value, token: token?.value,
        enablePending: enablePending, since: since,
        providerTags: providerTags, providerBranch: providerBranch, selectors: selectors)
    }
  }
  Issue.record("the plan has no brokerSourceWithSelectors call")
  throw NoBrokerCall()
}

private func providerName(in calls: [VerifierCall]) -> String? {
  for call in calls {
    if case .setProviderInfo(let name, _, _, _, _) = call { return name }
  }
  return nil
}

@Suite("PactBroker", .timeLimit(.minutes(1)))
struct PactBrokerTests {
  @Test("testDoesNotSetPublishVerificationResults")
  func brokerWithoutPublishing() throws {
    let broker = PactBroker(
      url: try #require(URL(string: "http://test.url")), auth: .token(.init("test-token")),
      providerName: "test provider", publishResults: nil)
    let calls = try plan(broker)
    let source = try brokerSource(in: calls)

    #expect(source.url == "http://test.url")
    #expect(providerName(in: calls) == "test provider")
    #expect(source.token == "test-token")
    #expect(source.username == nil)
    #expect(source.password == nil)
    #expect(source.providerTags.isEmpty)
    #expect(source.providerBranch == nil)
    #expect(!source.enablePending)
    #expect(source.since == nil)
    #expect(!calls.contains { if case .setPublishOptions = $0 { true } else { false } })
  }

  @Test("testSetsPublishVerificationResultsDetails")
  func publishingSetsVersionAndTags() throws {
    let tags = ["test-tags", "dev-tag"]
    let broker = PactBroker(
      withProviderTags: tags, url: try #require(URL(string: "http://test.url/")), auth: .token(.init("test-token")),
      providerName: "test provider", publishResults: .init(providerVersion: "unit-test-version"))
    let calls = try plan(broker)
    let source = try brokerSource(in: calls)

    #expect(
      calls.contains(
        .setPublishOptions(providerVersion: "unit-test-version", buildURL: nil, providerTags: tags, providerBranch: nil)))
    #expect(source.providerTags == tags)
    #expect(!source.enablePending)
    #expect(source.since == nil)
  }

  @Test("testUsernamePasswordAuthOption")
  func basicAuthGoesToTheBrokerSource() throws {
    let broker = PactBroker(
      url: try #require(URL(string: "http://some.pact.broker.url")),
      auth: .auth(.init(username: "test-user", password: "test-pass")), providerName: "Test API Provider")
    let calls = try plan(broker)
    let source = try brokerSource(in: calls)

    #expect(source.url == "http://some.pact.broker.url")
    #expect(providerName(in: calls) == "Test API Provider")
    #expect(source.username == "test-user")
    #expect(source.password == "test-pass")
    #expect(source.token == nil)
  }

  @Test("testPactBrokerSetsProviderTags")
  func consumerSelectorsGoToTheBrokerSource() throws {
    let broker = PactBroker(
      url: try #require(URL(string: "http://test.pact.broker")), auth: .token(.init("some-test-token")),
      providerName: "Test API Provider",
      consumerVersionSelectors: [.branch("SIT"), .deployed(to: "prod")])
    let source = try brokerSource(in: try plan(broker))

    #expect(source.selectors == [#"{"branch":"SIT"}"#, #"{"deployed":true,"environment":"prod"}"#])
  }
}
