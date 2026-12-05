import Foundation
import PactSwift
import Testing

@Suite("RandomDecimal", .timeLimit(.minutes(2)))
struct RandomDecimalTests {
  @Test("testRandomDecimal")
  func defaultHasSixDigits() throws {
    let json = try parsed(.randomDecimal())
    #expect(json["digits"]?.number == 6)
    #expect(json["pact:generator:type"]?.string == "RandomDecimal")
    #expect(json["pact:matcher:type"]?.string == "decimal")
    #expect(try valueText(.randomDecimal()) == "1.23456")
    #expect(try encoded(.randomDecimal()) == #"{"digits":6,"pact:generator:type":"RandomDecimal","pact:matcher:type":"decimal","value":1.23456}"#)
  }

  /// The number text of `value`, cut from the encoded JSON because parsing would drop trailing zeros.
  private func valueText(_ value: PactValue) throws -> String {
    let text = try encoded(value)
    let range = try #require(text.range(of: #"(?<="value":)[0-9.]+(?=\})"#, options: .regularExpression))
    return String(text[range])
  }

  @Test("testRandomDecimal_WithDigits")
  func digitsAboveNineAreInvalid() throws {
    #expect(throws: IntegrationJSONError.invalidArgument("randomDecimal(digits:): digits 12 is above 9")) {
      try encoded(.randomDecimal(digits: 12))
    }
    #expect(try parsed(.randomDecimal(digits: 9))["digits"]?.number == 9)
  }

  @Test(arguments: [
    (1, "1.0"), (2, "1.2"), (3, "1.23"), (6, "1.23456"), (9, "1.23456789"),
  ])
  func theExampleHasTheFirstDigitsWithThePointAfterTheFirst(digits: Int, expected: String) throws {
    #expect(try valueText(.randomDecimal(digits: digits)) == expected)
  }

  @Test("testRandomDecimal_SetsRules")
  func setsRules() throws {
    #expect(try parsed(.randomDecimal(digits: 9))["digits"]?.number == 9)
  }
}
