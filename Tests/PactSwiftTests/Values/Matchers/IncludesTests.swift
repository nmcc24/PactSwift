import Foundation
import PactSwift
import Testing

@Suite("IncludesLike", .timeLimit(.minutes(2)))
struct IncludesTests {
  @Test("testInitsWith_ArrayArgument")
  func andWithTwoRules() throws {
    let text = try encoded(.includes(["Foo", "Bar"], combine: .and))
    #expect(text == #"{"pact:matcher:type":[{"pact:matcher:type":"include","value":"Foo"},{"pact:matcher:type":"include","value":"Bar"}],"value":"Foo Bar"}"#)
  }

  @Test("testInitsWith_VariadicArgument")
  func orBecomesARegex() throws {
    let text = try encoded(.includes(["Foo", "Bar", "Baz"], combine: .or))
    #expect(text == #"{"pact:matcher:type":"regex","regex":".*(Foo|Bar|Baz).*","value":"Foo Bar Baz"}"#)
  }

  @Test("testInitsWith_ArrayArgument_AndGeneratedValue")
  func andWithGeneratedValueFromAnArray() throws {
    let text = try encoded(.includes(["I'm", "Teapot"], combine: .and, generate: "I'm a little Teapot"))
    #expect(text == #"{"pact:matcher:type":[{"pact:matcher:type":"include","value":"I'm"},{"pact:matcher:type":"include","value":"Teapot"}],"value":"I'm a little Teapot"}"#)
  }

  @Test("testInitsWith_VariadicArgument_AndGeneratedValue")
  func andWithGeneratedValue() throws {
    let text = try encoded(.includes(["Teapot", "I'm"], generate: "I'm a big Teapot"))
    #expect(text == #"{"pact:matcher:type":[{"pact:matcher:type":"include","value":"Teapot"},{"pact:matcher:type":"include","value":"I'm"}],"value":"I'm a big Teapot"}"#)
  }

  @Test("testMatcher_IncludesLike_SetsRules")
  func everyAndRuleIsAnIncludeWithItsValue() throws {
    let json = try parsed(.includes(["Teapot", "I'm"], combine: .and, generate: "I'm a big Teapot"))
    let rules = try #require(json["pact:matcher:type"]?.items)
    #expect(rules.count == 2)
    #expect(rules.allSatisfy { $0["pact:matcher:type"]?.string == "include" })
    #expect(rules.compactMap { $0["value"]?.string } == ["Teapot", "I'm"])
  }

  @Test func oneValueStillUsesTheArrayForm() throws {
    let text = try encoded(.includes(["Foo"]))
    #expect(text == #"{"pact:matcher:type":[{"pact:matcher:type":"include","value":"Foo"}],"value":"Foo"}"#)
  }

  @Test func orEscapesTheValues() throws {
    let text = try encoded(.includes(["Foo", "B.r"], combine: .or))
    #expect(text == #"{"pact:matcher:type":"regex","regex":".*(Foo|B\\.r).*","value":"Foo B.r"}"#)
  }

  // MARK: - The example contains every value

  /// A matcher check that models the core's regex matching of the whole text, in which `.` does not match a newline.
  private static let wholeTextSource = ExampleSource(regexMatcherCheck: { pattern, text in
    guard let expression = try? NSRegularExpression(pattern: "^(?:" + pattern + ")$") else { return nil }
    let range = NSRange(text.startIndex..<text.endIndex, in: text)
    return expression.firstMatch(in: text, range: range) == nil ? .noMatch("no match") : nil
  })

  private func reason(_ value: PactValue, header: String? = nil, using source: ExampleSource = fixedSource()) -> String? {
    do {
      _ = try IntegrationJSON.parameter(
        value, at: header == nil ? .query : .header, examples: source, headerName: header)
      return nil
    } catch {
      if case .invalidArgument(let message) = error { return message }
      return "\(error)"
    }
  }

  @Test func andExampleWithEveryValueIsWritten() throws {
    _ = try encoded(.includes(["paid", "open"], generate: "paid and open"))
  }

  @Test func andExampleMissingAValueThrows() {
    #expect(
      reason(.includes(["paid"], generate: "Order is open"))
        == "includes(_:combine:generate:): the example 'Order is open' does not contain 'paid', so the matcher would reject its own example"
    )
  }

  @Test func andComparesUTF8BytesNotCharacters() {
    // `"e\u{301}" == "\u{e9}"` in Swift, but the core compares bytes.
    #expect(
      reason(.includes(["e\u{301}"], generate: "caf\u{e9}"))
        == "includes(_:combine:generate:): the example 'caf\u{e9}' does not contain 'e\u{301}', so the matcher would reject its own example"
    )
    #expect(reason(.includes(["e"], generate: "e\u{301}")) == nil)
    #expect(reason(.includes(["\u{e9}"], generate: "caf\u{e9}")) == nil)
  }

  @Test func andInAListHeaderChecksEachElement() {
    #expect(
      reason(.includes(["json"], generate: "text/html, application/json"), header: "Accept")
        == "includes(_:combine:generate:): element 'text/html' of the comma-separated header value does not contain 'json', so the matcher would reject its own example"
    )
  }

  @Test func andInAPlainHeaderUsesTheTrimmedValue() {
    #expect(reason(.includes(["json"], generate: " application/json "), header: "Content-Type") == nil)
  }

  @Test func orWithOneNewlineValueIsAccepted() {
    // The newline is inside the chosen alternative, so `.*` on both sides matches nothing.
    #expect(reason(.includes(["a\nb"], combine: .or), using: Self.wholeTextSource) == nil)
  }

  @Test func orWithTwoNewlineValuesThrows() throws {
    // Whichever alternative is chosen, the other value's newline is left for a `.*`, which does not match it.
    let text = try #require(reason(.includes(["a\nb", "c\nd"], combine: .or), using: Self.wholeTextSource))
    #expect(text.hasPrefix("includes(_:combine:generate:): "))
  }
}
