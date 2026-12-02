import Foundation
import PactSwift
import Testing

@Suite("RegexLike", .timeLimit(.minutes(2)))
struct RegexLikeTests {
  @Test("testMatcher_RegexLike_InitsWithValue")
  func initsWithValue() throws {
    let json = try parsed(.regex(#"\d{4}-\d{2}-\d{2}"#, example: "2020-11-04"))
    #expect(json["value"]?.string == "2020-11-04")
  }

  @Test("testMatcher_RegexLike_SetsRules")
  func setsRules() throws {
    let text = try encoded(.regex(#"\d{4}-\d{2}-\d{2}"#, example: "2020-11-04"))
    #expect(text == #"{"pact:matcher:type":"regex","regex":"\\d{4}-\\d{2}-\\d{2}","value":"2020-11-04"}"#)
    let json = try TestJSON.parse(text)
    #expect(json["pact:matcher:type"]?.string == "regex")
    #expect(json["regex"]?.string == #"\d{4}-\d{2}-\d{2}"#)
  }
}
