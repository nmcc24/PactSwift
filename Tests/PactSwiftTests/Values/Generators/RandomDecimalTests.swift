import Foundation
import PactSwift
import Testing

@Suite("RandomDecimal")
struct RandomDecimalTests {
  @Test("testRandomDecimal")
  func defaultHasSixDigits() throws {
    for source in allExampleSources() {
      let json = try parsed(.randomDecimal(), using: source)
      #expect(json["digits"]?.number == 6)
      #expect(json["pact:generator:type"]?.string == "RandomDecimal")
      #expect(json["pact:matcher:type"]?.string == "decimal")
      let value = try #require(json["value"]?.number)
      #expect(String(Int(value)).count == 6)
      #expect(try encoded(.randomDecimal(), using: source).contains("."))
    }
    #expect(try encoded(.randomDecimal()) == #"{"digits":6,"pact:generator:type":"RandomDecimal","pact:matcher:type":"decimal","value":111111.0}"#)
  }

  @Test("testRandomDecimal_WithDigits")
  func digitsAreCappedAtNine() throws {
    for source in allExampleSources() {
      let json = try parsed(.randomDecimal(digits: 12), using: source)
      #expect(json["digits"]?.number == 9)
      let value = try #require(json["value"]?.number)
      #expect(String(Int(value)).count == 9)
    }
  }

  @Test("testRandomDecimal_SetsRules")
  func setsRules() throws {
    #expect(try parsed(.randomDecimal(digits: 12))["digits"]?.number == 9)
  }
}
