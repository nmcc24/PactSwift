import Foundation
import PactSwift
import Testing

@Suite("OneOf", .timeLimit(.minutes(2)))
struct OneOfTests {
  @Test("testMatcher_OneOf_InitsWithStringValue")
  func initsWithStrings() throws {
    let text = try encoded(.oneOf(["enabled", "disabled"]))
    #expect(text == #"{"pact:matcher:type":"regex","regex":"^(enabled|disabled)$","value":"enabled"}"#)
  }

  @Test("testMatcher_OneOf_InitsWithIntValue")
  func initsWithInts() throws {
    #expect(try encoded(.oneOf([3, 1, 2])) == #"{"pact:matcher:type":"regex","regex":"^(3|1|2)$","value":3}"#)
  }

  @Test("testMatcher_OneOf_InitsWithDecimal")
  func initsWithDecimals() throws {
    let text = try encoded(.oneOf([.decimal(decimal("100.15")), .decimal(decimal("100.24"))]))
    #expect(text == #"{"pact:matcher:type":"regex","regex":"^(100\\.15|100\\.24)$","value":100.15}"#)
  }

  @Test("testMatcher_OneOf_InitsWithFloat")
  func initsWithDoubles() throws {
    #expect(try encoded(.oneOf([100.15, 100.24])) == #"{"pact:matcher:type":"regex","regex":"^(100\\.15|100\\.24)$","value":100.15}"#)
  }

  @Test("testMatcher_OneOf_UsingOutOfBoundsIndex")
  func fourInts() throws {
    #expect(try encoded(.oneOf([1, 2, 3, 4])) == #"{"pact:matcher:type":"regex","regex":"^(1|2|3|4)$","value":1}"#)
  }

  @Test("testMatcher_OneOf_InitsWithArray")
  func initsWithAnArray() throws {
    let values: [PactValue] = ["enabled", "disabled"]
    #expect(try encoded(.oneOf(values)) == #"{"pact:matcher:type":"regex","regex":"^(enabled|disabled)$","value":"enabled"}"#)
  }

  @Test("testMatcher_OneOf_SetsRules")
  func setsRules() throws {
    let json = try parsed(.oneOf(["A", "B", "C"]))
    #expect(json["pact:matcher:type"]?.string == "regex")
    #expect(json["regex"]?.string == "^(A|B|C)$")
  }

  @Test func dropsDuplicatesInOrder() throws {
    #expect(try encoded(.oneOf(["on", "off", "on"])) == #"{"pact:matcher:type":"regex","regex":"^(on|off)$","value":"on"}"#)
  }

  @Test func valuesWithTheSameTextAreOneAlternative() throws {
    let text = try encoded(.oneOf([1, 1.0, .decimal(1), "1"]))
    #expect(text == #"{"pact:matcher:type":"regex","regex":"^(1|1\\.0)$","value":1}"#)
  }

  @Test func escapesMetacharacters() throws {
    #expect(try parsed(.oneOf(["a+b", "c-d"]))["regex"]?.string == #"^(a\+b|c\-d)$"#)
  }

  @Test func booleansUseTheirJSONSpelling() throws {
    #expect(try parsed(.oneOf([true, false]))["regex"]?.string == "^(true|false)$")
  }
}
