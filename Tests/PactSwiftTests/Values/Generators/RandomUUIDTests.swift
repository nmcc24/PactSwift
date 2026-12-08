import Foundation
import PactSwift
import Testing

/// The example of every format is the version 4 shaped UUID `00000000-0000-4000-8000-000000000000`.
@Suite("RandomUUID", .timeLimit(.minutes(2)))
struct RandomUUIDTests {
  private func json(_ format: PactValue.UUIDFormat? = nil) throws -> TestJSON {
    if let format { return try parsed(.randomUUID(format: format)) }
    return try parsed(.randomUUID())
  }

  @Test("testRandomUUIDExampleGenerator")
  func exampleParsesAsAUUID() throws {
    let result = try json()
    #expect(result["value"]?.string == "00000000-0000-4000-8000-000000000000")
    #expect(UUID(uuidString: try #require(result["value"]?.string)) != nil)
    #expect(result["pact:generator:type"]?.string == "Uuid")
    #expect(result["pact:matcher:type"]?.string == "regex")
    #expect(result["regex"] != nil)
  }

  @Test("testRandomUUIDDefaultFormat")
  func defaultFormat() throws {
    let result = try json()
    #expect(result["value"]?.string?.count == 36)
    #expect(result["format"]?.string == "upper-case-hyphenated")
  }

  @Test("testRandomUUIDUpperCaseHyphenatedFormat")
  func upperCaseHyphenated() throws {
    let result = try json(.uppercaseHyphenated)
    let value = try #require(result["value"]?.string)
    #expect(value == "00000000-0000-4000-8000-000000000000")
    #expect(matches(value, regex: try #require(result["regex"]?.string).dropFirst().dropLast().description))
    #expect(result["format"]?.string == "upper-case-hyphenated")
  }

  @Test("testRandomUUIDSimpleFormat")
  func simple() throws {
    let result = try json(.simple)
    let value = try #require(result["value"]?.string)
    #expect(value == "00000000000040008000000000000000")
    #expect(result["regex"]?.string == "^[0-9a-f]{32}$")
    #expect(matches(value, regex: "[0-9a-f]{32}"))
    #expect(result["format"]?.string == "simple")
  }

  @Test("testRandomUUIDLowerCaseHyphenatedFormat")
  func lowerCaseHyphenated() throws {
    let result = try json(.lowercaseHyphenated)
    #expect(result["value"]?.string == "00000000-0000-4000-8000-000000000000")
    #expect(result["format"]?.string == "lower-case-hyphenated")
    #expect(try encoded(.randomUUID(format: .lowercaseHyphenated)) == #"{"format":"lower-case-hyphenated","pact:generator:type":"Uuid","pact:matcher:type":"regex","regex":"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$","value":"00000000-0000-4000-8000-000000000000"}"#)
  }

  @Test("testRandomUUIDURNFormat")
  func urn() throws {
    let result = try json(.urn)
    #expect(result["value"]?.string == "urn:uuid:00000000-0000-4000-8000-000000000000")
    #expect(result["format"]?.string == "URN")
    #expect(result["regex"]?.string?.hasPrefix("^urn:uuid:") == true)
  }

  @Test func upperCaseUsesUpperCaseHexInTheRegex() throws {
    let text = try encoded(.randomUUID())
    #expect(text == #"{"format":"upper-case-hyphenated","pact:generator:type":"Uuid","pact:matcher:type":"regex","regex":"^[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}$","value":"00000000-0000-4000-8000-000000000000"}"#)
  }
}
