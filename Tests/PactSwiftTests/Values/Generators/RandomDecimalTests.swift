import Foundation
import PactSwift
import Testing

@Suite("RandomDecimal", .timeLimit(.minutes(2)))
struct RandomDecimalTests {
  @Test("testRandomDecimal")
  func defaultHasSixDigits() throws {
    for source in allExampleSources() {
      let json = try parsed(.randomDecimal(), using: source)
      #expect(json["digits"]?.number == 6)
      #expect(json["pact:generator:type"]?.string == "RandomDecimal")
      #expect(json["pact:matcher:type"]?.string == "decimal")
      let text = try valueText(.randomDecimal(), using: source)
      #expect(matches(text, regex: #"[1-9][0-9]*\.[0-9]+"#))
      #expect(text.filter(\.isNumber).count == 6)
    }
    #expect(try encoded(.randomDecimal()) == #"{"digits":6,"pact:generator:type":"RandomDecimal","pact:matcher:type":"decimal","value":1.00000}"#)
  }

  /// The number text of `value`, cut from the encoded JSON because parsing would drop trailing zeros.
  private func valueText(_ value: PactValue, using source: ExampleSource) throws -> String {
    let text = try encoded(value, using: source)
    let range = try #require(text.range(of: #"(?<="value":)[0-9.]+(?=\})"#, options: .regularExpression))
    return String(text[range])
  }

  @Test("testRandomDecimal_WithDigits")
  func digitsAboveNineAreInvalid() throws {
    for source in allExampleSources() {
      #expect(throws: IntegrationJSONError.invalidArgument("randomDecimal(digits:): digits 12 is above 9")) {
        try encoded(.randomDecimal(digits: 12), using: source)
      }
      #expect(try parsed(.randomDecimal(digits: 9), using: source)["digits"]?.number == 9)
      #expect(try valueText(.randomDecimal(digits: 9), using: source).filter(\.isNumber).count == 9)
    }
  }

  @Test(arguments: [1, 2, 3])
  func smallDigitCountsKeepThePointInsideTheDigits(digits: Int) throws {
    for source in allExampleSources() {
      let text = try valueText(.randomDecimal(digits: digits), using: source)
      #expect(matches(text, regex: #"[1-9][0-9]*\.[0-9]+"#))
      #expect(text.filter(\.isNumber).count == Swift.max(digits, 2))
    }
  }

  @Test("testRandomDecimal_SetsRules")
  func setsRules() throws {
    #expect(try parsed(.randomDecimal(digits: 9))["digits"]?.number == 9)
  }
}
