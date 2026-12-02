import Foundation
import PactSwift
import Testing

@Suite("MatchNull", .timeLimit(.minutes(2)))
struct MatchNullTests {
  @Test("testMatcher_MatchNull")
  func valueIsNull() throws {
    #expect(try encoded(.matchNull()) == #"{"pact:matcher:type":"null","value":null}"#)
    #expect(try parsed(.matchNull())["value"] == TestJSON.null)
  }

  @Test("testMatcher_MatchNull_SetsRules")
  func setsRules() throws {
    #expect(try parsed(.matchNull())["pact:matcher:type"]?.string == "null")
  }
}
