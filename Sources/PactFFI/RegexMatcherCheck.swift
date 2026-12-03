internal import CPactFFI

/// Runs the Pact core's own regex matcher, the one the mock server uses, on one pattern and example, with no mock
/// server. The core matches the whole value (Oniguruma with a whole-string search), and compiles the pattern at
/// match time, not when it parses the definition, so an invalid pattern and a value that does not match both come
/// back from the match and are both reported here.
///
/// The calls take neither of the core's mock-server locks, so any thread may make them.
package enum RegexMatcherCheck {
  package enum Failure: Error, Sendable, Equatable {
    /// The pattern or the example contains NUL, which no C string can carry.
    case containsNUL
    /// The core could not compile the pattern. `message` is the core's.
    case invalidPattern(message: String)
    /// The pattern does not match the whole example. `message` is the core's.
    case noMatch(message: String)
    /// Any other answer: a definition the core could not read, a panic, or a message this code does not know.
    case unexpected(message: String)
  }

  /// nil when the core's regex matcher accepts `example` for `pattern`.
  package static func failure(pattern: String, example: String) -> Failure? {
    PactLogging.bootstrap()
    let expression = "matching(regex, '\(quoted(pattern))', '\(quoted(example))')"
    do {
      return try unsafe withCString(
        expression, argument: "expression",
        example, argument: "example"
      ) { (expressionText, exampleText) throws(FFIError) -> Failure? in
        unsafe run(expressionText, exampleText, pattern: pattern, example: example)
      }
    } catch {
      if case .invalidCString = error { return .containsNUL }
      return .unexpected(message: error.description)
    }
  }

  /// Escapes a text for a quoted string of a matcher definition. Every backslash and every quote becomes a
  /// \uXXXX escape, so the token holds no raw backslash and no raw quote and always ends at its closing quote; the
  /// core's lexer decodes the escapes back. It works on Unicode scalars, so a quote followed by a combining mark is
  /// still escaped.
  private static func quoted(_ text: String) -> String {
    var result = ""
    for scalar in text.unicodeScalars {
      switch scalar {
      case "\\": result += "\\u005c"
      case "'": result += "\\u0027"
      default: result.unicodeScalars.append(scalar)
      }
    }
    return result
  }

  @unsafe private static func run(
    _ expression: UnsafePointer<CChar>,
    _ exampleText: UnsafePointer<CChar>,
    pattern: String,
    example: String
  ) -> Failure? {
    guard let definition = unsafe pactffi_parse_matcher_definition(expression) else {
      return .unexpected(message: "the core returned no matcher definition")
    }
    defer { unsafe pactffi_matcher_definition_delete(definition) }

    // The error string is the caller's to free.
    if let message = unsafe pactffi_matcher_definition_error(definition) {
      let text = unsafe takeOwnedConstCString(message) ?? "no message"
      return .unexpected(message: text)
    }

    guard let iterator = unsafe pactffi_matcher_definition_iter(definition) else {
      return .unexpected(message: "the matcher definition holds no rule")
    }
    // The iterator owns the rule it hands out, and is deleted before the definition.
    defer { unsafe pactffi_matching_rule_iter_delete(iterator) }
    guard let item = unsafe pactffi_matching_rule_iter_next(iterator),
      let rule = unsafe pactffi_matching_rule_pointer(item)
    else {
      return .unexpected(message: "the matcher definition holds no rule")
    }

    guard let message = unsafe takeOwnedConstCString(pactffi_matches_string_value(rule, exampleText, exampleText, 0))
    else { return nil }
    return classify(message, pattern: pattern, example: example)
  }

  /// Sorts the core's answer to a failed match: the pattern did not compile (the message starts with the pattern,
  /// quoted, and "is not a valid regular expression"), the pattern did not match the whole example (the message
  /// is exactly the core's "Expected" text), or anything else, which is never reported as a failed match.
  static func classify(_ message: String, pattern: String, example: String) -> Failure {
    if message.hasPrefix("'\(pattern)' is not a valid regular expression") {
      return .invalidPattern(message: message)
    }
    if message == "Expected '\(example)' to match '\(pattern)'" {
      return .noMatch(message: message)
    }
    return .unexpected(message: message)
  }
}
