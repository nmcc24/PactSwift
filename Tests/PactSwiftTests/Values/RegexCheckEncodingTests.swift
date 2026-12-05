import PactSwift
import Testing

/// What `ValueEncoder` hands to the regex check, with a check that rejects the text "bad". No Pact core is involved.
@Suite("Regex check encoding", .timeLimit(.minutes(2)))
struct RegexCheckEncodingTests {
  private static let source = ExampleSource(
    regexExample: { _ in .success("bad") },
    regexMatcherCheck: { _, text in text == "bad" ? .noMatch("bad text") : nil })

  /// A core that generates an accepted value for every pattern, and rejects the text "bad".
  private static let goodCore = ExampleSource(
    regexExample: { _ in .success("ok") },
    regexMatcherCheck: { _, text in text == "bad" ? .noMatch("bad text") : nil })

  /// A check that rejects only the empty text.
  private static let emptySource = ExampleSource(regexMatcherCheck: { _, text in text.isEmpty ? .noMatch("empty text") : nil })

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

  @Test func theExampleOfARegexGeneratorIsChecked() {
    #expect(reason(.randomString(regex: "[a-z]+", example: "bad")) == "randomString(regex:example:): bad text")
    #expect(reason(.randomString(regex: "[a-z]+", example: "ok"), using: Self.goodCore) == nil)
  }

  /// The core generates "bad" for every pattern of this source, and the example is fine: the value that the core
  /// generates at run time is judged too, because the mock server's matcher will see it.
  @Test func aValueTheCoreGeneratesIsChecked() {
    #expect(
      reason(.randomString(regex: "[a-z]+", example: "ok"))
        == "randomString(regex:example:): bad text (a value the Pact core generates)")
  }

  @Test func underAnExactExampleOnlyTheExampleIsChecked() {
    #expect(reason(.randomString(regex: "[a-z]+", example: "ok", verification: .exactExample)) == nil)
    #expect(
      reason(.randomString(regex: "[a-z]+", example: "bad", verification: .exactExample))
        == "randomString(regex:example:): bad text")
  }

  @Test func anExactExampleWithANULIsRejectedByTheCheck() {
    let source = ExampleSource(
      regexExample: { _ in .success("ok") },
      regexMatcherCheck: { _, _ in .containsNUL("nul text") })
    #expect(
      reason(.randomString(regex: "[a-z]+", example: "ok", verification: .exactExample), using: source)
        == "randomString(regex:example:): nul text")
  }

  /// Oniguruma cannot compile every pattern that the core's generator reads, so under `.exactExample` such a pattern,
  /// and any other answer of the core, is accepted.
  @Test func anExactExampleAcceptsAPatternOnigurumaCannotCompile() {
    for failure in [RegexCheckFailure.invalidPattern("not valid"), .unexpected("odd")] {
      let source = ExampleSource(regexExample: { _ in .success("ok") }, regexMatcherCheck: { _, _ in failure })
      #expect(reason(.randomString(regex: "[a-z]+", example: "ok", verification: .exactExample), using: source) == nil)
      #expect(
        reason(.randomString(regex: "[a-z]+", example: "ok"), using: source)
          == "randomString(regex:example:): " + failure.message)
    }
  }

  @Test func anOrIncludesExampleIsChecked() {
    #expect(reason(.includes(["x"], combine: .or, generate: "bad")) == "includes(_:combine:generate:): bad text")
    #expect(reason(.includes(["x"], combine: .or)) == nil)
  }

  /// Under `equality` (an exact example, or a path) only the generator reads the pattern, so the matcher's engine
  /// never sees it.
  @Test func aGeneratorWithoutARegexMatcherIsNotChecked() {
    #expect(reason(.randomString(regex: "[a-z]+", example: "ok", verification: .exactExample)) == nil)
    #expect(reason(.randomString(regex: "[a-z]+", example: "ok"), at: .path) == nil)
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
