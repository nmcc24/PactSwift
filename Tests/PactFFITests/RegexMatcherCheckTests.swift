@testable import PactFFI
import Testing

private struct Row: Sendable, CustomTestStringConvertible {
  let pattern: String
  let example: String
  var testDescription: String { "\(pattern) | \(example)" }
}

/// S4's table: the core matches the whole value. An accepted row passes; any other is a no-match.
private struct MatchingRow: Sendable, CustomTestStringConvertible {
  let pattern: String
  let example: String
  let accepted: Bool
  var testDescription: String { "\(accepted ? "accepts" : "rejects") \(pattern) | \(example)" }
}

private let matchingRows: [MatchingRow] = [
  MatchingRow(pattern: #"\d+"#, example: "123", accepted: true),
  MatchingRow(pattern: #"^\d+$"#, example: "123", accepted: true),
  MatchingRow(pattern: "[a-z]+", example: "abc", accepted: true),
  MatchingRow(pattern: #"/users/\d+"#, example: "/users/42", accepted: true),
  MatchingRow(pattern: "foo|bar", example: "foo", accepted: true),
  MatchingRow(pattern: #"\d+"#, example: "abc123def", accepted: false),
  MatchingRow(pattern: #"\d+"#, example: "123abc", accepted: false),
  MatchingRow(pattern: "[a-z]+", example: "ABC", accepted: false),
  MatchingRow(pattern: #"/users/\d+"#, example: "/api/users/42/extra", accepted: false),
  MatchingRow(pattern: "foo|bar", example: "foobar", accepted: false),
  MatchingRow(pattern: "it's", example: "its", accepted: false),
  MatchingRow(pattern: "", example: "", accepted: true),
  MatchingRow(pattern: "a\nb", example: "a\nb", accepted: true),
]

/// A message and the answer `classify` must give for it, with the pattern `p` and the example `e`.
private struct ClassifyRow: Sendable, CustomTestStringConvertible {
  let message: String
  let pattern: String
  let example: String
  let expected: RegexMatcherCheck.Failure
  var testDescription: String { message }
}

private let classifyRows: [ClassifyRow] = [
  ClassifyRow(
    message: "'(' is not a valid regular expression - end pattern with unmatched parenthesis", pattern: "(",
    example: "a",
    expected: .invalidPattern(message: "'(' is not a valid regular expression - end pattern with unmatched parenthesis")),
  ClassifyRow(
    message: "Expected 'a' to match 'p'", pattern: "p", example: "a",
    expected: .noMatch(message: "Expected 'a' to match 'p'")),
  ClassifyRow(
    message: "INTERNAL ERROR: function panicked", pattern: "p", example: "a",
    expected: .unexpected(message: "INTERNAL ERROR: function panicked")),
  // A message about another pattern or example is not this check's answer.
  ClassifyRow(
    message: "Expected 'x' to match 'y'", pattern: "p", example: "a",
    expected: .unexpected(message: "Expected 'x' to match 'y'")),
  ClassifyRow(
    message: "'(' is not a valid regular expression - x", pattern: ")", example: "a",
    expected: .unexpected(message: "'(' is not a valid regular expression - x")),
  ClassifyRow(
    message: "Expected 'a' to match 'p' and more", pattern: "p", example: "a",
    expected: .unexpected(message: "Expected 'a' to match 'p' and more")),
]

private let acceptedRows: [Row] = [
  Row(pattern: #"[^/]+"#, example: #"a"#),
  Row(pattern: #"it's"#, example: #"it's"#),
  Row(pattern: #"\d{2}'\d{2}"#, example: #"12'34"#),
  Row(pattern: #"a\\"#, example: #"a\"#),
  Row(pattern: #"é+"#, example: #"éé"#),
  Row(pattern: #"a\\'b"#, example: #"a\'b"#),
  Row(pattern: #"'\\"#, example: #"'\"#),
  // Pins the pattern's quoting: with only quotes escaped, the core's string decoder turns a doubled backslash into one,
  // and Oniguruma then reads the pattern as a quote, which does not match the six-character example.
  Row(pattern: #"\\u0027"#, example: #"\u0027"#),
  // `\x5C` is a backslash to Oniguruma; the core's string decoder leaves `\x` alone.
  Row(pattern: #"\x5Cu0027"#, example: #"\u0027"#),
]

@Suite("Regex matcher check", .timeLimit(.minutes(2)))
struct RegexMatcherCheckTests {
  @Test(arguments: matchingRows)
  fileprivate func theCoreMatchesTheWholeValue(_ row: MatchingRow) {
    let failure = RegexMatcherCheck.failure(pattern: row.pattern, example: row.example)
    if row.accepted {
      #expect(failure == nil, "\(row.testDescription)")
    } else {
      #expect(
        failure == .noMatch(message: "Expected '\(row.example)' to match '\(row.pattern)'"),
        "\(row.testDescription)")
    }
  }

  @Test(arguments: classifyRows)
  fileprivate func theAnswerIsClassifiedInThreeWays(_ row: ClassifyRow) {
    #expect(RegexMatcherCheck.classify(row.message, pattern: row.pattern, example: row.example) == row.expected)
  }

  /// The classification depends on the core echoing the decoded pattern exactly.
  @Test func anInvalidPatternWithAQuoteAndABackslashIsReportedAsSuch() {
    let pattern = #"('\\"#
    let failure = RegexMatcherCheck.failure(pattern: pattern, example: "a")
    guard case .invalidPattern(let message)? = failure else {
      Issue.record("expected invalidPattern, got \(String(describing: failure))")
      return
    }
    #expect(message.hasPrefix("'\(pattern)' is not a valid regular expression"), "\(message)")
  }

  @Test func anInvalidPatternIsReportedAsSuch() {
    let failure = RegexMatcherCheck.failure(pattern: "(", example: "a")
    guard case .invalidPattern(let message)? = failure else {
      Issue.record("expected invalidPattern, got \(String(describing: failure))")
      return
    }
    #expect(message.hasPrefix("'(' is not a valid regular expression - "))
  }

  @Test(arguments: acceptedRows)
  fileprivate func quotesAndBackslashesReachTheCoreAsWritten(_ row: Row) {
    #expect(RegexMatcherCheck.failure(pattern: row.pattern, example: row.example) == nil)
  }

  @Test func nulIsRejectedBeforeTheCore() {
    #expect(RegexMatcherCheck.failure(pattern: "a\0", example: "a") == .containsNUL)
    #expect(RegexMatcherCheck.failure(pattern: "a", example: "a\0") == .containsNUL)
  }
}
