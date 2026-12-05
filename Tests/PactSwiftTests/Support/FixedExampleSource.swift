import Foundation
import PactSwift

/// Deterministic examples, so that the tests can assert exact JSON strings: integers are the lower bound, strings
/// repeat the first character of the alphabet, and the clock and the UUID are constants. The fake Pact core
/// "generates" the value 123 for each pattern of `generatablePatterns` and refuses every other pattern.
func fixedSource(generatablePatterns: Set<String> = [#"\d{3}"#]) -> ExampleSource {
  ExampleSource(
    nextInt: { $0.lowerBound },
    uuid: { UUID(uuidString: "E621E1F8-C36C-495A-93FC-0C247A3E6E5F") ?? UUID() },
    now: { Date(timeIntervalSince1970: 1_600_000_000) },
    timeZone: TimeZone(secondsFromGMT: 0) ?? .gmt,
    regexExample: { pattern in
      generatablePatterns.contains(pattern)
        ? .success("123") : .failure(.unavailable(reason: "no fixed example for \(pattern)"))
    })
}

/// The fixed source and the system source: shape assertions run against both.
func allExampleSources() -> [ExampleSource] {
  [fixedSource(), ExampleSource()]
}

/// The body JSON of a value with the fixed examples.
func encoded(_ value: PactValue) throws -> String {
  try IntegrationJSON.body(value, examples: fixedSource())
}

/// The body JSON of a value with the given examples.
func encoded(_ value: PactValue, using source: ExampleSource) throws -> String {
  try IntegrationJSON.body(value, examples: source)
}

/// A decimal from its text, without the rounding of a float literal.
func decimal(_ text: String) -> Decimal {
  Decimal(string: text) ?? .nan
}

/// The parsed body JSON of a value with the given examples (the fixed ones by default).
func parsed(_ value: PactValue, using source: ExampleSource = fixedSource()) throws -> TestJSON {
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
