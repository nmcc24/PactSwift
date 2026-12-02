import Foundation
import PactSwift
import Testing

@Suite("RandomUUID", .timeLimit(.minutes(2)))
struct RandomUUIDTests {
  private func json(_ format: UUIDFormat? = nil, using source: ExampleSource) throws -> TestJSON {
    if let format { return try parsed(.randomUUID(format: format), using: source) }
    return try parsed(.randomUUID(), using: source)
  }

  @Test("testRandomUUIDExampleGenerator")
  func exampleParsesAsAUUID() throws {
    for source in allExampleSources() {
      let result = try json(using: source)
      #expect(UUID(uuidString: try #require(result["value"]?.string)) != nil)
      #expect(result["pact:generator:type"]?.string == "Uuid")
      #expect(result["pact:matcher:type"]?.string == "regex")
      #expect(result["regex"] != nil)
    }
  }

  @Test("testRandomUUIDDefaultFormat")
  func defaultFormat() throws {
    for source in allExampleSources() {
      let result = try json(using: source)
      #expect(result["value"]?.string?.count == 36)
      #expect(result["format"]?.string == "upper-case-hyphenated")
    }
  }

  @Test("testRandomUUIDUpperCaseHyphenatedFormat")
  func upperCaseHyphenated() throws {
    for source in allExampleSources() {
      let result = try json(.uppercaseHyphenated, using: source)
      let value = try #require(result["value"]?.string)
      #expect(value.count == 36)
      #expect(matches(value, regex: try #require(result["regex"]?.string).dropFirst().dropLast().description))
      #expect(result["format"]?.string == "upper-case-hyphenated")
    }
  }

  @Test("testRandomUUIDSimpleFormat")
  func simple() throws {
    for source in allExampleSources() {
      let result = try json(.simple, using: source)
      let value = try #require(result["value"]?.string)
      #expect(value.count == 32)
      #expect(result["regex"]?.string == "^[0-9a-f]{32}$")
      #expect(matches(value, regex: "[0-9a-f]{32}"))
      #expect(result["format"]?.string == "simple")
    }
  }

  @Test("testRandomUUIDLowerCaseHyphenatedFormat")
  func lowerCaseHyphenated() throws {
    for source in allExampleSources() {
      let result = try json(.lowercaseHyphenated, using: source)
      let value = try #require(result["value"]?.string)
      #expect(value.count == 36)
      #expect(value == value.lowercased())
      #expect(result["format"]?.string == "lower-case-hyphenated")
    }
    #expect(try encoded(.randomUUID(format: .lowercaseHyphenated)) == #"{"format":"lower-case-hyphenated","pact:generator:type":"Uuid","pact:matcher:type":"regex","regex":"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$","value":"e621e1f8-c36c-495a-93fc-0c247a3e6e5f"}"#)
  }

  @Test("testRandomUUIDURNFormat")
  func urn() throws {
    for source in allExampleSources() {
      let result = try json(.urn, using: source)
      let value = try #require(result["value"]?.string)
      #expect(value.hasPrefix("urn:uuid:"))
      #expect(result["format"]?.string == "URN")
      #expect(result["regex"]?.string?.hasPrefix("^urn:uuid:") == true)
    }
  }

  @Test func upperCaseUsesUpperCaseHexInTheRegex() throws {
    let text = try encoded(.randomUUID())
    #expect(text == #"{"format":"upper-case-hyphenated","pact:generator:type":"Uuid","pact:matcher:type":"regex","regex":"^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$","value":"E621E1F8-C36C-495A-93FC-0C247A3E6E5F"}"#)
  }

  @Test func simpleAndUrnExamplesFromTheFixedSource() throws {
    #expect(try parsed(.randomUUID(format: .simple))["value"]?.string == "e621e1f8c36c495a93fc0c247a3e6e5f")
    #expect(try parsed(.randomUUID(format: .urn))["value"]?.string == "urn:uuid:e621e1f8-c36c-495a-93fc-0c247a3e6e5f")
  }
}
