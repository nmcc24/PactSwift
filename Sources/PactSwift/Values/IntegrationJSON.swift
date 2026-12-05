public import Foundation

/// The source of the example values that generators write into the pact.
///
/// `ExampleSource()` is the system source. Tests inject fixed closures. Regex examples and regex checks need the
/// Pact core, so the caller supplies `regexExample` and `regexMatcherCheck`; the defaults give no example and
/// accept every regex. `Pact.run` uses `ExampleSource.pactCore()`.
package struct ExampleSource: Sendable {
  /// A random integer in the range.
  package var nextInt: @Sendable (ClosedRange<Int>) -> Int
  package var uuid: @Sendable () -> UUID
  package var now: @Sendable () -> Date
  /// Used for the formats of date and time generators. Examples are written in UTC by default, so a pact is the
  /// same on every machine.
  package var timeZone: TimeZone
  package var regexExample: @Sendable (String) -> Result<String, RegexExampleFailure>
  /// Checks a `.regex` matcher with the Pact core's matcher: nil accepts it; otherwise why not. The default accepts
  /// every regex.
  package var regexMatcherCheck: @Sendable (_ pattern: String, _ example: String) -> RegexCheckFailure?

  package init(
    nextInt: @escaping @Sendable (ClosedRange<Int>) -> Int = { Int.random(in: $0) },
    uuid: @escaping @Sendable () -> UUID = { UUID() },
    now: @escaping @Sendable () -> Date = { Date() },
    timeZone: TimeZone = .gmt,
    regexExample: @escaping @Sendable (String) -> Result<String, RegexExampleFailure> = { _ in .failure(.noCore) },
    regexMatcherCheck: @escaping @Sendable (_ pattern: String, _ example: String) -> RegexCheckFailure? = { _, _ in nil }
  ) {
    self.nextInt = nextInt
    self.uuid = uuid
    self.now = now
    self.timeZone = timeZone
    self.regexExample = regexExample
    self.regexMatcherCheck = regexMatcherCheck
  }

  package func randomBool() -> Bool { nextInt(0...1) == 0 }

  package func randomString(count: Int, from alphabet: String) -> String {
    let characters = Array(alphabet)
    guard !characters.isEmpty, count > 0 else { return "" }
    var result = ""
    for _ in 0..<count {
      let index = Swift.min(Swift.max(nextInt(0...(characters.count - 1)), 0), characters.count - 1)
      result.append(characters[index])
    }
    return result
  }

  package func string(matchingRegex pattern: String) -> Result<String, RegexExampleFailure> { regexExample(pattern) }
}

/// Why the Pact core's regex matcher rejected an example. Each case holds the reason, without the location.
package enum RegexCheckFailure: Sendable, Equatable {
  /// The example does not match the pattern as a whole.
  case noMatch(String)
  /// The pattern or the example contains a NUL character.
  case containsNUL(String)
  /// Oniguruma cannot compile the pattern.
  case invalidPattern(String)
  /// Any other answer of the core.
  case unexpected(String)

  package var message: String {
    switch self {
    case .noMatch(let text), .containsNUL(let text), .invalidPattern(let text), .unexpected(let text):
      return text
    }
  }
}

/// Why a regex example could not be made, as text for the reason of the error.
package enum RegexExampleFailure: Error, Sendable, Equatable {
  /// The core refused the pattern. `reason` follows "could not generate an example".
  case unavailable(reason: String)
  /// The source has no Pact core (the default source, which tests use).
  case noCore
  /// The pattern was refused before the core was called. `reason` is the whole explanation.
  case refusedBeforeTheCore(reason: String)
}

package enum IntegrationJSONError: Error, Sendable, Equatable {
  /// The message names the constructor and the bad value.
  case invalidArgument(String)
  case nonFiniteNumber
  case regexExampleUnavailable(pattern: String, reason: String)
  /// The example source has no Pact core, so it cannot make a regex example.
  case regexExampleNeedsCore(pattern: String)
  /// An array or an object was given as a header, query or path value.
  case notAParameterValue(String)
}

package enum ParameterLocation: Sendable { case header, query, path }

/// One header, query or path value for the core, and the example of its matcher or generator.
package struct EncodedParameter: Sendable, Equatable {
  /// The text for the core; nil only for `.null` at `.query`.
  package var text: String?
  /// The `value` of a matcher or generator as the text the core writes; nil for a plain value. Nil too for a matcher
  /// or generator that writes no `value` member, which switches off the checks that read it (none does today), and
  /// for a matcher with a `null` value, such as `matchNull()` at `.query`.
  package var matcherExample: String?
}

/// Encodes ``PactValue`` trees to the integration JSON that the Pact core reads.
///
/// The text is deterministic: object keys are sorted by Unicode scalar value, there is no whitespace, and encoding
/// the same value with the same examples twice gives byte-identical text.
package enum IntegrationJSON {
  /// Compact JSON text for `pactffi_with_body`.
  package static func body(_ value: PactValue, examples: ExampleSource) throws(IntegrationJSONError) -> String {
    let encoder = ValueEncoder(examples: examples, atPath: false)
    let tree = try encoder.encode(value)
    return try JSONWriter.write(tree)
  }

  /// The body JSON and its example, from one encode. The example is the body with every matcher and generator
  /// replaced by its example value, which is what the Pact core writes into the pact file. A source with random
  /// examples gives the same values in both texts.
  package static func bodyAndExample(
    _ value: PactValue,
    examples: ExampleSource
  ) throws(IntegrationJSONError) -> (body: String, example: String) {
    let encoder = ValueEncoder(examples: examples, atPath: false)
    let tree = try encoder.encode(value)
    let body = try JSONWriter.write(tree)
    let example = try JSONWriter.write(tree.plainExample)
    return (body, example)
  }

  /// The example of a body: its JSON without any matcher or generator.
  package static func example(_ value: PactValue, examples: ExampleSource) throws(IntegrationJSONError) -> String {
    let pair = try bodyAndExample(value, examples: examples)
    return pair.example
  }

  /// The text for one header, query or path value. A plain scalar is `{"value":"<text>"}` at `.header` and `.query`
  /// and its raw text at `.path`; a matcher or generator is its JSON object; `.null` gives `nil`, which a query
  /// parameter reads as "no value".
  ///
  /// Inside the object of a matcher or generator, a scalar `value` is written as a string, because headers,
  /// queries and paths are text. At `.path` every generator uses an `equality` matcher. Arrays and objects throw
  /// `notAParameterValue`, also as the `value` of a matcher (`.eachLike`, `.like(["a"])`). `.null` throws at
  /// `.header` and `.path`, also as the `value` of a matcher (`.matchNull()`).
  package static func parameter(
    _ value: PactValue,
    at location: ParameterLocation,
    examples: ExampleSource,
    headerName: String? = nil
  ) throws(IntegrationJSONError) -> String? {
    try encodedParameter(value, at: location, examples: examples, headerName: headerName).text
  }

  /// The same encoding as ``parameter(_:at:examples:headerName:)``, with the example of a matcher or generator.
  /// `matcherExample` lets the caller check what the core will write as the example.
  package static func encodedParameter(
    _ value: PactValue,
    at location: ParameterLocation,
    examples: ExampleSource,
    headerName: String? = nil
  ) throws(IntegrationJSONError) -> EncodedParameter {
    switch value.kind {
    case .string(let text): return EncodedParameter(text: try plainParameter(text, at: location), matcherExample: nil)
    case .int(let number): return EncodedParameter(text: try plainParameter(String(number), at: location), matcherExample: nil)
    case .double(let number):
      guard number.isFinite else { throw .nonFiniteNumber }
      return EncodedParameter(text: try plainParameter(number.description, at: location), matcherExample: nil)
    case .decimal(let number):
      guard !number.isNaN else { throw .nonFiniteNumber }
      return EncodedParameter(text: try plainParameter(number.description, at: location), matcherExample: nil)
    case .bool(let flag): return EncodedParameter(text: try plainParameter(flag ? "true" : "false", at: location), matcherExample: nil)
    case .null:
      guard location == .query else { throw .notAParameterValue("null cannot be a \(location) value") }
      return EncodedParameter(text: nil, matcherExample: nil)
    case .array: throw .notAParameterValue("an array cannot be a \(location) value")
    case .object: throw .notAParameterValue("an object cannot be a \(location) value")
    case .matched, .generated:
      let encoder = ValueEncoder(
        examples: examples, atPath: location == .path, headerName: location == .header ? headerName : nil)
      var tree = try encoder.encode(value)
      var matcherExample: String?
      if case .object(var members) = tree, let member = members["value"] {
        switch member {
        case .array, .object:
          throw .notAParameterValue("a matcher or generator with an array or object value cannot be a \(location) value")
        case .null where location != .query:
          throw .notAParameterValue("a matcher with a null value cannot be a \(location) value")
        default: break
        }
        members["value"] = member.stringifiedScalar
        if case .string(let text)? = members["value"] { matcherExample = text }
        tree = .object(members)
      }
      return EncodedParameter(text: try JSONWriter.write(tree), matcherExample: matcherExample)
    }
  }

  /// A plain value's text for the core. At `.header` and `.query` it is wrapped as `{"value":"<text>"}`: the core
  /// reads every header and query value as integration JSON, and returns that object's `value` unchanged, so text
  /// that is itself JSON (`{"page":1}`) reaches the pact as written. A path is never wrapped: a plain path starts
  /// with `/`, which is never JSON.
  private static func plainParameter(_ text: String, at location: ParameterLocation) throws(IntegrationJSONError) -> String {
    guard location != .path else { return text }
    return try JSONWriter.write(.object(["value": .string(text)]))
  }

  /// Backslash-escapes the characters that Rust's `regex::escape` escapes.
  package static func escapeRegex(_ literal: String) -> String {
    let special: Set<Unicode.Scalar> = ["\\", ".", "+", "*", "?", "(", ")", "|", "[", "]", "{", "}", "^", "$", "#", "&", "-", "~"]
    // Scalars, not characters: a combining mark after a metacharacter makes one character that is not in the set.
    var result = ""
    for scalar in literal.unicodeScalars {
      if special.contains(scalar) { result.unicodeScalars.append("\\") }
      result.unicodeScalars.append(scalar)
    }
    return result
  }
}

/// The keys in Unicode scalar order, the order of the writer.
func sortedKeys<Value>(of dictionary: [String: Value]) -> [String] {
  dictionary.keys.sorted { $0.unicodeScalars.lexicographicallyPrecedes($1.unicodeScalars) }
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
  /// A number written as given, such as a decimal with a fractional part.
  case number(String)
  case array([JSONValue]), object([String: JSONValue])

  /// The tree without matchers, as the Pact core reads it: an object with a `pact:matcher:type` key becomes its
  /// `value` (or `null` when it has none), and other objects and arrays map their members.
  var plainExample: JSONValue {
    switch self {
    case .object(let members):
      if members[matcherTypeKey] != nil { return members["value"]?.plainExample ?? .null }
      var plain: [String: JSONValue] = [:]
      for (key, member) in members { plain[key] = member.plainExample }
      return .object(plain)
    case .array(let items):
      return .array(items.map { $0.plainExample })
    default:
      return self
    }
  }

  /// A scalar as a string; anything else unchanged. For header, query and path values.
  var stringifiedScalar: JSONValue {
    switch self {
    case .int(let number): return .string(String(number))
    case .double(let number): return .string(number.description)
    case .decimal(let number): return .string(number.description)
    case .number(let text): return .string(text)
    case .bool(let flag): return .string(flag ? "true" : "false")
    default: return self
    }
  }

  /// A double that always has a fractional part, written as its own shortest text (`1e-300`, `1e+21`).
  static func fractional(_ value: Double) throws(IntegrationJSONError) -> JSONValue {
    guard value.isFinite else { throw .nonFiniteNumber }
    let text = value.description
    let hasFraction = text.contains(".") || text.contains("e") || text.contains("E")
    return .number(hasFraction ? text : text + ".0")
  }

  /// A decimal that always has a fractional part (`1234` is `1234.0`), as the `decimal` matcher requires.
  static func fractional(_ value: Decimal) throws(IntegrationJSONError) -> JSONValue {
    guard !value.isNaN else { throw .nonFiniteNumber }
    let text = value.description
    let hasFraction = text.contains(".") || text.contains("e") || text.contains("E")
    return .number(hasFraction ? text : text + ".0")
  }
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
    case .number(let text): output += text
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
      let keys = sortedKeys(of: members)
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
  let examples: ExampleSource
  /// A path value cannot carry a type matcher with a generator, so every generator uses `equality` there.
  let atPath: Bool
  /// The name of the header being encoded, nil elsewhere. The Pact core trims a header value, and splits the value
  /// of a list header on commas, before it matches, so a regex example is checked the same way.
  var headerName: String?

  func encode(_ value: PactValue) throws(IntegrationJSONError) -> JSONValue {
    switch value.kind {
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
      // Sorted, so that a stateful example source gives the same output on every run.
      for key in sortedKeys(of: members) {
        guard let member = members[key] else { continue }
        let child = try encode(member)
        encoded[key] = child
      }
      return .object(encoded)
    case .matched(let matcher): return try encodeMatcher(matcher)
    case .generated(let generator): return try encodeGenerator(generator)
    }
  }
}
