import Foundation
import PactSwift
import Testing

@Suite("IntegerLike", .timeLimit(.minutes(2)))
struct IntegerLikeTests {
  @Test("testMatcher_IntegerLike_InitsWithValue")
  func initsWithValue() throws {
    #expect(try encoded(.integerLike(1234)) == #"{"pact:matcher:type":"integer","value":1234}"#)
  }

  @Test("testMatcher_IntegerLike_SetsRules")
  func setsRules() throws {
    #expect(try parsed(.integerLike(1234))["pact:matcher:type"]?.string == "integer")
  }
}
