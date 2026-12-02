import Foundation
import PactSwift
import Testing

@Suite("DecimalLike", .timeLimit(.minutes(2)))
struct DecimalLikeTests {
  @Test("testMatcher_DecimalLike_InitsWithValue")
  func initsWithValue() throws {
    #expect(try encoded(.decimalLike(decimal("1234"))) == #"{"pact:matcher:type":"decimal","value":1234.0}"#)
    #expect(try encoded(.decimalLike(decimal("1234.56"))) == #"{"pact:matcher:type":"decimal","value":1234.56}"#)
    #expect(try encoded(.decimalLike(1234.56)) == #"{"pact:matcher:type":"decimal","value":1234.56}"#)
  }

  @Test("testMatcher_DecimalLike_SetsRules")
  func setsRules() throws {
    #expect(try parsed(.decimalLike(1234.0))["pact:matcher:type"]?.string == "decimal")
  }

  @Test func wholeNumbersAlwaysHaveAFractionalPart() throws {
    #expect(try encoded(.decimalLike(1234.0)) == #"{"pact:matcher:type":"decimal","value":1234.0}"#)
    #expect(try encoded(.decimalLike(decimal("0"))) == #"{"pact:matcher:type":"decimal","value":0.0}"#)
    #expect(try encoded(.decimalLike(decimal("-5"))) == #"{"pact:matcher:type":"decimal","value":-5.0}"#)
  }

  @Test func nonFiniteDoubleFailsWhenEncoded() {
    #expect(throws: IntegrationJSONError.nonFiniteNumber) { try encoded(.decimalLike(.infinity)) }
  }

  @Test func integerLiteralIsUnambiguous() throws {
    #expect(try encoded(.decimalLike(1234)) == #"{"pact:matcher:type":"decimal","value":1234.0}"#)
  }

  @Test func doubleExponentFormsStayNumbers() throws {
    let small = try parsed(.decimalLike(1e-7))
    #expect(small["value"]?.number == 1e-7)
    let large = try parsed(.decimalLike(1e21))
    #expect(large["value"]?.number == 1e21)
    #expect(try encoded(.decimalLike(1e21)) == #"{"pact:matcher:type":"decimal","value":1e+21}"#)
  }

  @Test func smallAndLargeFiniteDoublesEncode() throws {
    #expect(try encoded(.decimalLike(1e-300)) == #"{"pact:matcher:type":"decimal","value":1e-300}"#)
    #expect(try parsed(.decimalLike(5e-324))["value"]?.number == 5e-324)
    #expect(try parsed(.decimalLike(1e300))["value"]?.number == 1e300)
  }
}
