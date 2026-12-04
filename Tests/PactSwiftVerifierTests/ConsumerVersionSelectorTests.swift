import Foundation
import PactFFI
import PactSwiftVerifier
import Testing

private struct NoBrokerCall: Error {}

/// The text the core receives for each selector: the broker call's selectors.
private func sentAll(_ selectors: [ConsumerVersionSelector]) throws -> [String] {
  let broker = PactBroker(
    url: try #require(URL(string: "https://broker.url")), auth: .token(.init("t")), providerName: "P",
    providerBranch: "main", consumerVersionSelectors: selectors)
  let calls = try ProviderVerifier.Options(provider: .init(port: 1234), pactsSource: .broker(broker)).plan().calls
  for call in calls {
    if case .brokerSourceWithSelectors(_, _, _, _, _, _, _, _, let selectors, _) = call {
      return selectors
    }
  }
  Issue.record("the plan has no brokerSourceWithSelectors call")
  throw NoBrokerCall()
}

/// The text the core receives for a selector: the one entry of the broker call's selectors.
private func sent(_ selector: ConsumerVersionSelector) throws -> String {
  try #require(sentAll([selector]).first)
}

/// Every factory with the JSON it must send (section "Encoding to the core's JSON" of the design).
private let encodings: [(String, String)] = [
  ("mainBranch()", #"{"mainBranch":true}"#),
  ("mainBranch(consumer:)", #"{"consumer":"web","mainBranch":true}"#),
  ("branch(_:)", #"{"branch":"feature/login"}"#),
  ("branch(_:consumer:)", #"{"branch":"feature/login","consumer":"web"}"#),
  ("matchingBranch()", #"{"matchingBranch":true}"#),
  ("deployedOrReleased()", #"{"deployedOrReleased":true}"#),
  ("deployed(to:)", #"{"deployed":true,"environment":"production"}"#),
  ("released(in:consumer:)", #"{"consumer":"ios","environment":"app-store","released":true}"#),
]

private func selector(named name: String) -> ConsumerVersionSelector {
  switch name {
  case "mainBranch()": .mainBranch()
  case "mainBranch(consumer:)": .mainBranch(consumer: "web")
  case "branch(_:)": .branch("feature/login")
  case "branch(_:consumer:)": .branch("feature/login", consumer: "web")
  case "matchingBranch()": .matchingBranch()
  case "deployedOrReleased()": .deployedOrReleased()
  case "deployed(to:)": .deployed(to: "production")
  default: .released(in: "app-store", consumer: "ios")
  }
}

@Suite("ConsumerVersionSelector", .timeLimit(.minutes(1)))
struct ConsumerVersionSelectorTests {
  @Test("testVersionSelectorInitializes")
  func defaults() throws {
    #expect(try sent(.branch("test-branch")) == #"{"branch":"test-branch"}"#)
  }

  @Test("testVersionSelectorSetsConsumer")
  func consumer() throws {
    let selector = ConsumerVersionSelector.branch("test-branch", consumer: "api-consumer")
    #expect(try sent(selector) == #"{"branch":"test-branch","consumer":"api-consumer"}"#)
  }

  @Test("testVersionSelectorJSONString")
  func jsonString() throws {
    let selector = ConsumerVersionSelector.branch("feature/x", consumer: "api-consumer")
    #expect(try sent(selector) == #"{"branch":"feature/x","consumer":"api-consumer"}"#)
  }

  @Test(arguments: encodings)
  func everySelectorEncodes(_ name: String, _ json: String) throws {
    #expect(try sent(selector(named: name)) == json)
  }

  @Test
  func selectorsKeepTheirOrder() throws {
    let sentSelectors = try sentAll([.mainBranch(), .branch("a"), .deployedOrReleased()])
    #expect(sentSelectors == [#"{"mainBranch":true}"#, #"{"branch":"a"}"#, #"{"deployedOrReleased":true}"#])
  }

  @Test
  func slashesAreNotEscaped() throws {
    #expect(try sent(.branch("feature/login")) == #"{"branch":"feature/login"}"#)
  }

  @Test
  func quotesAndBackslashesAreEscaped() throws {
    struct Sent: Decodable { var branch: String }
    let name = #"a"b\c"#
    let text = try sent(.branch(name))
    #expect(try JSONDecoder().decode(Sent.self, from: Data(text.utf8)).branch == name)
  }

  @Test
  func equalityFollowsTheSelector() {
    #expect(ConsumerVersionSelector.branch("a") == .branch("a", consumer: nil))
    #expect(ConsumerVersionSelector.branch("a") != .branch("b"))
    #expect(ConsumerVersionSelector.deployed(to: "x") != .released(in: "x"))
    #expect(ConsumerVersionSelector.mainBranch() != .mainBranch(consumer: "c"))
    let all: Set<ConsumerVersionSelector> = [
      .mainBranch(), .branch("a"), .matchingBranch(), .deployedOrReleased(), .deployed(to: "x"), .released(in: "x"),
    ]
    #expect(all.count == 6)
  }
}
