import Foundation
import PactSwift
import Testing

@Suite("DecimalLike")
struct DecimalLikeTests {
  @Test("testMatcher_DecimalLike_InitsWithValue")
  func initsWithValue() throws {
    #expect(try encoded(.decimalLike(1234)) == #"{"pact:matcher:type":"decimal","value":1234}"#)
    #expect(try encoded(.decimalLike(decimal("1234.56"))) == #"{"pact:matcher:type":"decimal","value":1234.56}"#)
  }

  @Test("testMatcher_DecimalLike_SetsRules")
  func setsRules() throws {
    #expect(try parsed(.decimalLike(1234))["pact:matcher:type"]?.string == "decimal")
  }
}
