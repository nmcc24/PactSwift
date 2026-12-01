internal import CPactFFI

/// Runs one date format through the Pact core's own matcher and generator, with no mock server. Only tests use
/// it, to check which formats the core can round-trip. It lives here because the test target cannot import
/// CPactFFI.
///
/// The three core calls run under the core's panic guard, which is a second line of defence only: callers must
/// not pass a format that is known to crash the core.
package enum DateFormatProbe {
  package struct Outcome: Sendable, Equatable {
    /// The core accepted the matcher definition, with its rule and generator.
    package var parsed: Bool
    /// The core's matcher accepted the example.
    package var exampleMatches: Bool
    /// The value the core's generator wrote, or nil when it wrote none.
    package var generated: String?
    /// The core's matcher accepted the generated value.
    package var generatedMatches: Bool
  }

  /// `kind` is `date`, `time` or `timestamp` (`datetime` is the same). `baseISO8601` is a full RFC 3339 instant,
  /// which the core reads in this process's local time zone.
  package static func check(kind: String, format: String, example: String, baseISO8601: String) -> Outcome {
    PactLogging.bootstrap()
    let failed = Outcome(parsed: false, exampleMatches: false, generated: nil, generatedMatches: false)

    guard let (keyword, contextKey) = Self.names(of: kind) else { return failed }

    let expression = "matching(\(keyword), '\(quoted(format))', '\(quoted(example))')"
    let context = "{\"\(contextKey)\":\"\(quoted(baseISO8601))\"}"
    let outcome: Outcome? = try? unsafe withCString(
      expression, argument: "expression",
      context, argument: "context",
      example, argument: "example"
    ) { (expressionText, contextText, exampleText) throws(FFIError) -> Outcome in
      unsafe run(expressionText, contextText, exampleText)
    }
    return outcome ?? failed
  }

  private static func names(of kind: String) -> (keyword: String, contextKey: String)? {
    switch kind {
    case "date": return ("date", "baseDate")
    case "time": return ("time", "baseTime")
    case "timestamp", "datetime": return ("datetime", "baseDateTime")
    default: return nil
    }
  }

  /// Escapes a text for a quoted string of a matcher definition, in one pass over the characters. The lexer reads
  /// `\'` as two characters but decodes `'`, so a quote can only be written that way. Two sequential
  /// replacements would, in the wrong order, rewrite the backslash of the inserted escape.
  static func quoted(_ text: String) -> String {
    var result = ""
    for character in text {
      switch character {
      case "\\": result += "\\\\"
      case "'": result += "\\u0027"
      default: result.append(character)
      }
    }
    return result
  }

  @unsafe private static func run(
    _ expression: UnsafePointer<CChar>,
    _ context: UnsafePointer<CChar>,
    _ example: UnsafePointer<CChar>
  ) -> Outcome {
    let failed = Outcome(parsed: false, exampleMatches: false, generated: nil, generatedMatches: false)

    guard let definition = unsafe pactffi_parse_matcher_definition(expression) else { return failed }
    defer { unsafe pactffi_matcher_definition_delete(definition) }

    // The error string is the caller's to free.
    if let message = unsafe pactffi_matcher_definition_error(definition) {
      _ = unsafe takeOwnedConstCString(message)
      return failed
    }

    guard let generator = unsafe pactffi_matcher_definition_generator(definition) else { return failed }
    guard let iterator = unsafe pactffi_matcher_definition_iter(definition) else { return failed }
    // The iterator owns the rule it hands out, and is deleted before the definition.
    defer { unsafe pactffi_matching_rule_iter_delete(iterator) }
    guard let item = unsafe pactffi_matching_rule_iter_next(iterator),
      let rule = unsafe pactffi_matching_rule_pointer(item)
    else { return failed }

    let exampleMatches = unsafe takeOwnedConstCString(pactffi_matches_string_value(rule, example, example, 0)) == nil
    guard let generated = unsafe takeOwnedConstCString(pactffi_generator_generate_string(generator, context)) else {
      return Outcome(parsed: true, exampleMatches: exampleMatches, generated: nil, generatedMatches: false)
    }
    let generatedMatches = generated.withCString { (text) -> Bool in
      unsafe takeOwnedConstCString(pactffi_matches_string_value(rule, example, text, 0)) == nil
    }
    return Outcome(parsed: true, exampleMatches: exampleMatches, generated: generated, generatedMatches: generatedMatches)
  }

  /// Copies a string the caller owns and frees it with `pactffi_string_delete`.
  @unsafe private static func takeOwnedConstCString(_ pointer: UnsafePointer<CChar>?) -> String? {
    unsafe takeOwnedCString(UnsafeMutablePointer(mutating: pointer))
  }
}
