import Foundation
import PactSwift

/// A source with a fake Pact core, so that the tests can assert exact JSON strings: the fake core "generates" the
/// value 123 for each pattern of `generatablePatterns` and refuses every other pattern. The examples that generators
/// write are fixed in `PactSwift` itself.
func fixedSource(generatablePatterns: Set<String> = [#"\d{3}"#]) -> ExampleSource {
  ExampleSource(
    regexExample: { pattern in
      generatablePatterns.contains(pattern)
        ? .success("123") : .failure(.unavailable(reason: "no fixed example for \(pattern)"))
    })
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
