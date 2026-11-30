import Foundation
import PactSwift
import Testing

@Suite("EachKeyLike")
struct EachKeyLikeTests {
  @Test("testMatcher_EachKeyLike_InitsWithStringValue")
  func initsWithStringValue() throws {
    #expect(try encoded(.eachKeyLike(["abc": "bar"])) == #"{"pact:matcher:type":"values","value":{"abc":"bar"}}"#)
  }

  @Test("testMatcher_EachKeyLike_InitsWithIntValue")
  func initsWithIntValue() throws {
    #expect(try encoded(.eachKeyLike(["abc": 123])) == #"{"pact:matcher:type":"values","value":{"abc":123}}"#)
  }

  @Test func childMatchersAreEncodedInsideTheMap() throws {
    let text = try encoded(.eachKeyLike(["abc": ["f": .like("v")]]))
    #expect(text == #"{"pact:matcher:type":"values","value":{"abc":{"f":{"pact:matcher:type":"type","value":"v"}}}}"#)
  }
}
