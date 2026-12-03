import PactSwift
import Testing

/// What `ValueEncoder` hands to the regex check, with a check that rejects the text "bad". No Pact core is involved.
@Suite("Regex check encoding", .timeLimit(.minutes(2)))
struct RegexCheckEncodingTests {
  private static let source = ExampleSource(
    regexExample: { _ in .success("bad") },
    regexMatcherCheck: { _, text in text == "bad" ? "bad text" : nil })

  /// A check that rejects only the empty text.
  private static let emptySource = ExampleSource(regexMatcherCheck: { _, text in text.isEmpty ? "empty text" : nil })

  private func reason(
    _ value: PactValue, header: String? = nil, at location: ParameterLocation? = nil, using source: ExampleSource? = nil
  ) -> String? {
    do {
      _ = try IntegrationJSON.parameter(
        value, at: location ?? (header == nil ? .query : .header), examples: source ?? Self.source, headerName: header)
      return nil
    } catch {
      if case .invalidArgument(let message) = error { return message }
      return "\(error)"
    }
  }

  @Test func aListHeaderIsCheckedPerTrimmedElement() {
    #expect(
      reason(.regex("p", example: "a,  bad ,c"), header: "Vary")
        == "regex(_:example:): element 'bad' of the comma-separated header value: bad text")
    #expect(reason(.regex("p", example: "a, b"), header: "accept") == nil)
  }

  @Test func otherHeadersAreTrimmedButNotSplit() {
    #expect(reason(.regex("p", example: "  bad "), header: "X-Other") == "regex(_:example:): bad text")
    #expect(reason(.regex("p", example: "a, bad"), header: "X-Other") == nil)
  }

  @Test func otherPlacesAreCheckedAsWritten() {
    #expect(reason(.regex("p", example: " bad")) == nil)
    #expect(reason(.regex("p", example: "bad")) == "regex(_:example:): bad text")
  }

  @Test func aGeneratedRegexExampleIsChecked() {
    #expect(reason(.randomString(regex: "[a-z]+")) == "randomString(regex:): bad text")
  }

  @Test func anOrIncludesExampleIsChecked() {
    #expect(reason(.includes(["x"], combine: .or, generate: "bad")) == "includes(_:combine:generate:): bad text")
    #expect(reason(.includes(["x"], combine: .or)) == nil)
  }

  /// Under `equality` (an exact example, or a path) only the generator reads the pattern, so the matcher's engine
  /// never sees it.
  @Test func aGeneratorWithoutARegexMatcherIsNotChecked() {
    #expect(reason(.randomString(regex: "[a-z]+", verification: .exactExample)) == nil)
    #expect(reason(.randomString(regex: "[a-z]+"), at: .path) == nil)
  }

  @Test func everyElementOfAListHeaderIsChecked() {
    #expect(
      reason(.regex("p", example: "a,,bad"), header: "Vary")
        == "regex(_:example:): element 'bad' of the comma-separated header value: bad text")
    // A trailing comma leaves an empty element, as the core's `split(',')` does.
    #expect(
      reason(.regex("p", example: "a,"), header: "Vary", using: Self.emptySource)
        == "regex(_:example:): element '' of the comma-separated header value: empty text")
  }
}
