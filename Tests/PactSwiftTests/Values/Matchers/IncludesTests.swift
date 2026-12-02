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
}
