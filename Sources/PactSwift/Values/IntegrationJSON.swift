public import Foundation

/// The source of the example values that generators write into the pact.
package protocol ExampleSource: Sendable {
  func randomInt(in range: ClosedRange<Int>) -> Int
  func randomBool() -> Bool
  func randomString(count: Int, from alphabet: String) -> String
  func uuid() -> UUID
  func now() -> Date
  /// Used for explicit date and time formats. ISO defaults always use UTC.
  var timeZone: TimeZone { get }
  func string(matchingRegex pattern: String) -> String?
}

/// Random examples from the system. Regex examples need the Pact core, so the caller supplies them.
package struct SystemExampleSource: ExampleSource {
  private let zone: TimeZone
  private let regexExample: @Sendable (String) -> String?

  package init(timeZone: TimeZone = .current, regexExample: @escaping @Sendable (String) -> String? = { _ in nil }) {
    self.zone = timeZone
    self.regexExample = regexExample
  }

  package var timeZone: TimeZone { zone }

  package func randomInt(in range: ClosedRange<Int>) -> Int { Int.random(in: range) }

  package func randomBool() -> Bool { Bool.random() }

  package func randomString(count: Int, from alphabet: String) -> String {
    let characters = Array(alphabet)
    guard !characters.isEmpty, count > 0 else { return "" }
    var result = ""
    for _ in 0..<count { result.append(characters[Int.random(in: 0..<characters.count)]) }
    return result
  }

  package func uuid() -> UUID { UUID() }

  package func now() -> Date { Date() }

  package func string(matchingRegex pattern: String) -> String? { regexExample(pattern) }
}

package enum IntegrationJSONError: Error, Sendable, Equatable {
  /// The message names the constructor and the bad value.
  case invalidArgument(String)
  case nonFiniteNumber
  case regexExampleUnavailable(pattern: String)
  /// An array or an object was given as a header, query or path value.
  case notAParameterValue(String)
}

package enum ParameterLocation: Sendable { case header, query, path }

/// Encodes ``PactValue`` trees to the integration JSON that the Pact core reads.
///
/// The text is deterministic: object keys are sorted by Unicode scalar value, there is no whitespace, and encoding
/// the same value with the same examples twice gives byte-identical text.
package enum IntegrationJSON {
  /// Compact JSON text for `pactffi_with_body`.
  package static func body(_ value: PactValue, examples: some ExampleSource) throws(IntegrationJSONError) -> String {
    let encoder = ValueEncoder(examples: examples, atPath: false)
    let tree = try encoder.encode(value)
    return try JSONWriter.write(tree)
  }

  /// The raw text for a plain scalar, and the JSON object text for a matcher or generator.
  /// At `.path` every generator uses an `equality` matcher. Arrays and objects throw `notAParameterValue`.
  package static func parameter(
    _ value: PactValue,
    at location: ParameterLocation,
    examples: some ExampleSource
  ) throws(IntegrationJSONError) -> String {
    switch value {
    case .string(let text): return text
    case .int(let number): return String(number)
    case .double(let number):
      guard number.isFinite else { throw .nonFiniteNumber }
      return number.description
    case .decimal(let number):
      guard !number.isNaN else { throw .nonFiniteNumber }
      return number.description
    case .bool(let flag): return flag ? "true" : "false"
    case .null: return "null"
    case .array: throw .notAParameterValue("an array cannot be a \(location) value")
    case .object: throw .notAParameterValue("an object cannot be a \(location) value")
    case .matched, .generated:
      let encoder = ValueEncoder(examples: examples, atPath: location == .path)
      let tree = try encoder.encode(value)
      return try JSONWriter.write(tree)
    }
  }

  /// Backslash-escapes the characters that Rust's `regex::escape` escapes.
  package static func escapeRegex(_ literal: String) -> String {
    let special: Set<Character> = ["\\", ".", "+", "*", "?", "(", ")", "|", "[", "]", "{", "}", "^", "$", "#", "&", "-", "~"]
    var result = ""
    for character in literal {
      if special.contains(character) { result.append("\\") }
      result.append(character)
    }
    return result
  }
}

let matcherTypeKey = "pact:matcher:type"
let generatorTypeKey = "pact:generator:type"

/// The one place that decides how an AND of `include` matchers is written: an array of include matchers under
/// `pact:matcher:type`. If the Pact core wants another shape, change only this function.
func includeAllMatcherType(_ values: [String]) -> JSONValue {
  var matchers: [JSONValue] = []
  for value in values {
    matchers.append(.object([matcherTypeKey: .string("include"), "value": .string(value)]))
  }
  return .array(matchers)
}

/// The JSON tree that ``JSONWriter`` serializes.
indirect enum JSONValue {
  case string(String), int(Int), double(Double), decimal(Decimal), bool(Bool), null
  case array([JSONValue]), object([String: JSONValue])
}

enum JSONWriter {
  static func write(_ value: JSONValue) throws(IntegrationJSONError) -> String {
    var output = ""
    try append(value, to: &output)
    return output
  }

  private static func append(_ value: JSONValue, to output: inout String) throws(IntegrationJSONError) {
    switch value {
    case .string(let text): appendString(text, to: &output)
    case .int(let number): output += String(number)
    case .double(let number):
      guard number.isFinite else { throw .nonFiniteNumber }
      output += number.description
    case .decimal(let number):
      guard !number.isNaN else { throw .nonFiniteNumber }
      output += number.description
    case .bool(let flag): output += flag ? "true" : "false"
    case .null: output += "null"
    case .array(let items):
      output += "["
      var first = true
      for item in items {
        if !first { output += "," }
        first = false
        try append(item, to: &output)
      }
      output += "]"
    case .object(let members):
      let keys = members.keys.sorted { $0.unicodeScalars.lexicographicallyPrecedes($1.unicodeScalars) }
      output += "{"
      var first = true
      for key in keys {
        guard let member = members[key] else { continue }
        if !first { output += "," }
        first = false
        appendString(key, to: &output)
        output += ":"
        try append(member, to: &output)
      }
      output += "}"
    }
  }

  private static func appendString(_ text: String, to output: inout String) {
    output += "\""
    for scalar in text.unicodeScalars {
      switch scalar {
      case "\"": output += "\\\""
      case "\\": output += "\\\\"
      case "\u{08}": output += "\\b"
      case "\u{0C}": output += "\\f"
      case "\n": output += "\\n"
      case "\r": output += "\\r"
      case "\t": output += "\\t"
      default:
        if scalar.value < 0x20 {
          let hex = String(scalar.value, radix: 16)
          output += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
        } else {
          output.unicodeScalars.append(scalar)
        }
      }
    }
    output += "\""
  }
}

/// Turns a ``PactValue`` into a ``JSONValue``. The matcher and generator cases live in `Matcher.swift` and
/// `Generator.swift`.
struct ValueEncoder {
  let examples: any ExampleSource
  /// A path value cannot carry a type matcher with a generator, so every generator uses `equality` there.
  let atPath: Bool

  func encode(_ value: PactValue) throws(IntegrationJSONError) -> JSONValue {
    switch value {
    case .string(let text): return .string(text)
    case .int(let number): return .int(number)
    case .double(let number): return .double(number)
    case .decimal(let number): return .decimal(number)
    case .bool(let flag): return .bool(flag)
    case .null: return .null
    case .array(let items):
      var encoded: [JSONValue] = []
      for item in items {
        let element = try encode(item)
        encoded.append(element)
      }
      return .array(encoded)
    case .object(let members):
      var encoded: [String: JSONValue] = [:]
      for (key, member) in members {
        let child = try encode(member)
        encoded[key] = child
      }
      return .object(encoded)
    case .matched(let matcher): return try encodeMatcher(matcher)
    case .generated(let generator): return try encodeGenerator(generator)
    }
  }
}
