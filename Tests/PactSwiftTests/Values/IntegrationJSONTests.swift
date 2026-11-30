import Foundation
import PactSwift
import Testing

@Suite("IntegrationJSON")
struct IntegrationJSONTests {
  @Test func writesScalars() throws {
    #expect(try encoded("text") == #""text""#)
    #expect(try encoded(42) == "42")
    #expect(try encoded(-7) == "-7")
    #expect(try encoded(1.5) == "1.5")
    #expect(try encoded(.decimal(decimal("1234.56"))) == "1234.56")
    #expect(try encoded(true) == "true")
    #expect(try encoded(false) == "false")
    #expect(try encoded(nil) == "null")
  }

  @Test func writesArraysInOrderWithoutWhitespace() throws {
    #expect(try encoded([3, 1, 2]) == "[3,1,2]")
    #expect(try encoded([]) == "[]")
    #expect(try encoded(.object([:])) == "{}")
  }

  @Test func sortsKeysByUnicodeScalar() throws {
    let value: PactValue = ["b": 1, "a": 2, "B": 3, "pact:matcher:type": 4, "pact:generator:type": 5, "é": 6, "z": 7]
    #expect(try encoded(value) == #"{"B":3,"a":2,"b":1,"pact:generator:type":5,"pact:matcher:type":4,"z":7,"é":6}"#)
  }

  @Test func sortsNestedObjects() throws {
    let value: PactValue = ["y": ["d": 1, "c": 2], "x": [["b": 1, "a": 2]]]
    #expect(try encoded(value) == #"{"x":[{"a":2,"b":1}],"y":{"c":2,"d":1}}"#)
  }

  @Test func escapesStrings() throws {
    #expect(try encoded(#"say "hi""#) == #""say \"hi\"""#)
    #expect(try encoded(#"back\slash"#) == #""back\\slash""#)
    #expect(try encoded("line\nbreak") == #""line\nbreak""#)
    #expect(try encoded("tab\tcr\rbs\u{08}ff\u{0C}") == #""tab\tcr\rbs\bff\f""#)
    #expect(try encoded("a\u{01}b") == #""a\u0001b""#)
    #expect(try encoded("\u{1F}") == #""\u001f""#)
    #expect(try encoded("a/b") == #""a/b""#)
    #expect(try encoded("héllo \u{1F600}") == "\"héllo \u{1F600}\"")
  }

  @Test func escapesObjectKeys() throws {
    #expect(try encoded(["a\"b": 1]) == #"{"a\"b":1}"#)
  }

  @Test func nonFiniteDoubleThrows() {
    #expect(throws: IntegrationJSONError.nonFiniteNumber) { try encoded(.double(.infinity)) }
    #expect(throws: IntegrationJSONError.nonFiniteNumber) { try encoded(.double(-.infinity)) }
    #expect(throws: IntegrationJSONError.nonFiniteNumber) { try encoded(.double(.nan)) }
    #expect(throws: IntegrationJSONError.nonFiniteNumber) { try encoded(.decimal(.nan)) }
    #expect(throws: IntegrationJSONError.nonFiniteNumber) { try encoded(["nested": [.double(.infinity)]]) }
  }

  @Test func encodingTwiceIsByteIdentical() throws {
    let value: PactValue = ["z": [1, 2, 3], "a": ["k1": 1, "k2": 2, "k3": 3, "k4": 4], "m": "text", "b": true]
    let first = try encoded(value)
    for _ in 0..<20 {
      #expect(try encoded(value) == first)
    }
  }

  @Test func escapeRegexEscapesExactlyTheRustSet() {
    let special = "\\.+*?()|[]{}^$#&-~"
    for character in special {
      #expect(IntegrationJSON.escapeRegex(String(character)) == "\\" + String(character))
    }
    #expect(IntegrationJSON.escapeRegex("plain text 123 /,:;<>=!@%_'\"`") == "plain text 123 /,:;<>=!@%_'\"`")
    #expect(IntegrationJSON.escapeRegex("100.15") == #"100\.15"#)
    #expect(IntegrationJSON.escapeRegex("a|b") == #"a\|b"#)
    #expect(IntegrationJSON.escapeRegex("") == "")
  }

  @Test func parameterPlainScalars() throws {
    let source = FixedExampleSource()
    #expect(try IntegrationJSON.parameter("plain", at: .header, examples: source) == "plain")
    #expect(try IntegrationJSON.parameter(12, at: .query, examples: source) == "12")
    #expect(try IntegrationJSON.parameter(1.5, at: .query, examples: source) == "1.5")
    #expect(try IntegrationJSON.parameter(.decimal(decimal("1.25")), at: .path, examples: source) == "1.25")
    #expect(try IntegrationJSON.parameter(true, at: .header, examples: source) == "true")
    #expect(try IntegrationJSON.parameter(nil, at: .header, examples: source) == "null")
  }

  @Test(arguments: [ParameterLocation.header, .query, .path])
  func parameterRejectsArraysAndObjects(location: ParameterLocation) {
    let source = FixedExampleSource()
    #expect(throws: IntegrationJSONError.self) { try IntegrationJSON.parameter([1, 2], at: location, examples: source) }
    #expect(throws: IntegrationJSONError.self) { try IntegrationJSON.parameter(["a": 1], at: location, examples: source) }
  }

  @Test func parameterRejectsNonFiniteNumbers() {
    let source = FixedExampleSource()
    #expect(throws: IntegrationJSONError.nonFiniteNumber) {
      try IntegrationJSON.parameter(.double(.nan), at: .query, examples: source)
    }
  }

  @Test func systemExampleSourceShapes() {
    let source = SystemExampleSource()
    #expect((1...3).contains(source.randomInt(in: 1...3)))
    #expect(source.randomString(count: 5, from: "ab").count == 5)
    #expect(source.randomString(count: 0, from: "ab").isEmpty)
    #expect(source.randomString(count: 3, from: "").isEmpty)
    #expect(source.string(matchingRegex: "x") == nil)
    let custom = SystemExampleSource(timeZone: .gmt, regexExample: { _ in "from-core" })
    #expect(custom.string(matchingRegex: "x") == "from-core")
    #expect(custom.timeZone == .gmt)
  }
}
