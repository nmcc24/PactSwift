import Foundation
import PactSwift
import Testing

@Suite("SomethingLike", .timeLimit(.minutes(2)))
struct LikeTests {
  @Test("testMatcher_SomethingLike_InitsWithValue")
  func initsWithValue() throws {
    #expect(try encoded(.like("TestString")) == #"{"pact:matcher:type":"type","value":"TestString"}"#)
    #expect(try encoded(.like(200)) == #"{"pact:matcher:type":"type","value":200}"#)
    #expect(try encoded(.like(123.45)) == #"{"pact:matcher:type":"type","value":123.45}"#)
    #expect(try encoded(.like(["foo": "bar"])) == #"{"pact:matcher:type":"type","value":{"foo":"bar"}}"#)
    #expect(try encoded(.like([1, 2, 3])) == #"{"pact:matcher:type":"type","value":[1,2,3]}"#)
  }

  @Test("testMatcher_SomethingLike_SetsRules")
  func setsRules() throws {
    #expect(try parsed(.like("test"))["pact:matcher:type"]?.string == "type")
  }

  @Test func singleElementArrayIsAllowed() throws {
    #expect(
      try encoded(.like([.integerLike(1)]))
        == #"{"pact:matcher:type":"type","value":[{"pact:matcher:type":"integer","value":1}]}"#)
  }

  @Test func matchersInArraysNestedDeeperAreAllowed() throws {
    #expect(try parsed(.like(["a": [.integerLike(1), .like("a")]]))["value"]?["a"]?.items?.count == 2)
  }
}
