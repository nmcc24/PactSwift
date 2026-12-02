import Foundation
import PactFFI
import PactSwiftVerifier
import Testing

private struct NoBrokerCall: Error {}

/// A JSON string or boolean, to compare two encodings of a selector without their key order.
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

/// The text the core receives for a selector: the one entry of the broker call's selectors.
private func sent(_ selector: VersionSelector) throws -> String {
  let broker = PactBroker(
    url: try #require(URL(string: "https://broker.url")), auth: .token(.init("t")), providerName: "P",
    consumerTags: [selector])
  let calls = try ProviderVerifier.Options(provider: .init(port: 1234), pactsSource: .broker(broker)).plan().calls
  for call in calls {
    if case .brokerSourceWithSelectors(_, _, _, _, _, _, _, _, let selectors, _) = call {
      return try #require(selectors.first)
    }
  }
  Issue.record("the plan has no brokerSourceWithSelectors call")
  throw NoBrokerCall()
}

@Suite("VersionSelector", .timeLimit(.minutes(1)))
struct VersionSelectorTests {
  @Test("testVersionSelectorInitializes")
  func defaults() throws {
    #expect(try sent(VersionSelector(tag: "test-tag")) == #"{"latest":true,"tag":"test-tag"}"#)
  }

  @Test("testVersionSelectorSetsFallbackTag")
  func fallbackTag() throws {
    let selector = VersionSelector(tag: "test-tag", fallbackTag: "fallback-tag")
    #expect(try sent(selector) == #"{"fallbackTag":"fallback-tag","latest":true,"tag":"test-tag"}"#)
  }

  @Test("testVersionSelectorSetsLatest")
  func latestFalse() throws {
    #expect(try sent(VersionSelector(tag: "test-tag", latest: false)) == #"{"latest":false,"tag":"test-tag"}"#)
  }

  @Test("testVersionSelectorSetsConsumer")
  func consumer() throws {
    let selector = VersionSelector(tag: "test-tag", consumer: "api-consumer")
    #expect(try sent(selector) == #"{"consumer":"api-consumer","latest":true,"tag":"test-tag"}"#)
  }

  @Test("testVersionSelectorJSONString")
  func jsonString() throws {
    let selector = VersionSelector(tag: "test", fallbackTag: "main", latest: true, consumer: "api-consumer")
    #expect(try sent(selector) == #"{"consumer":"api-consumer","fallbackTag":"main","latest":true,"tag":"test"}"#)
  }

  @Test
  func encodingMatchesOneX() throws {
    let selectors = [
      VersionSelector(tag: "prod", fallbackTag: "main", latest: true, consumer: "Test-app"),
      VersionSelector(tag: "v2.3.5", fallbackTag: "prod", latest: false, consumer: "Web-app"),
      VersionSelector(tag: "test-tag"),
      VersionSelector(tag: "test-tag", latest: false),
    ]
    for selector in selectors {
      // 1.x encoded with a plain encoder; the key order differs, the content must not.
      let oneX = String(decoding: try JSONEncoder().encode(selector), as: UTF8.self)
      let now = try sent(selector)
      #expect(
        try JSONDecoder().decode([String: SelectorValue].self, from: Data(now.utf8))
          == JSONDecoder().decode([String: SelectorValue].self, from: Data(oneX.utf8)))
    }
    #expect(
      try sent(selectors[0]) == #"{"consumer":"Test-app","fallbackTag":"main","latest":true,"tag":"prod"}"#)
    #expect(try sent(selectors[2]) == #"{"latest":true,"tag":"test-tag"}"#)
  }
}
