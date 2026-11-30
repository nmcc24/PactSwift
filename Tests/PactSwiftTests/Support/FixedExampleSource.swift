import Foundation
import PactSwift

/// Deterministic examples, so that the tests can assert exact JSON strings.
struct FixedExampleSource: ExampleSource {
  var regexExamples: [String: String] = [#"\d{3}"#: "123"]

  func randomInt(in range: ClosedRange<Int>) -> Int { range.lowerBound }
  func randomBool() -> Bool { true }
  func randomString(count: Int, from alphabet: String) -> String {
    guard let first = alphabet.first, count > 0 else { return "" }
    return String(repeating: first, count: count)
  }
  func uuid() -> UUID { UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F") ?? UUID() }
  func now() -> Date { Date(timeIntervalSince1970: 1_600_000_000) }
  var timeZone: TimeZone { TimeZone(secondsFromGMT: 0) ?? .gmt }
  func string(matchingRegex pattern: String) -> String? { regexExamples[pattern] }
}

/// The fixed source and the system source: shape assertions run against both.
func allExampleSources() -> [any ExampleSource] {
  [FixedExampleSource(), SystemExampleSource()]
}

/// The body JSON of a value with the fixed examples.
func encoded(_ value: PactValue) throws -> String {
  try IntegrationJSON.body(value, examples: FixedExampleSource())
}

/// The body JSON of a value with the given examples.
func encoded(_ value: PactValue, using source: any ExampleSource) throws -> String {
  try IntegrationJSON.body(value, examples: source)
}

/// A decimal from its text, without the rounding of a float literal.
func decimal(_ text: String) -> Decimal {
  Decimal(string: text) ?? .nan
}

/// The parsed body JSON of a value with the given examples (the fixed ones by default).
func parsed(_ value: PactValue, using source: any ExampleSource = FixedExampleSource()) throws -> TestJSON {
  try TestJSON.parse(encoded(value, using: source))
}

/// A formatter that reads the explicit formats of the date and time generators.
func exampleFormatter(_ format: String, timeZone: TimeZone) -> DateFormatter {
  let formatter = DateFormatter()
  formatter.locale = Locale(identifier: "en_US_POSIX")
  formatter.timeZone = timeZone
  formatter.dateFormat = format
  return formatter
}

/// Whether the whole text matches the regular expression.
func matches(_ text: String, regex: String) -> Bool {
  text.range(of: regex, options: .regularExpression) == text.startIndex..<text.endIndex
}
