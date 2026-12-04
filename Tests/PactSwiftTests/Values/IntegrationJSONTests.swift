import Foundation
import os
import PactSwift
import Testing

@Suite("IntegrationJSON", .timeLimit(.minutes(2)))
struct IntegrationJSONTests {
  @Test func writesScalars() throws {
    #expect(try encoded("text") == #""text""#)
    #expect(try encoded(42) == "42")
    #expect(try encoded(-7) == "-7")
    #expect(try encoded(1.5) == "1.5")
    #expect(try encoded(.decimal(decimal("1234.56"))) == "1234.56")
    #expect(try encoded(true) == "true")
    #expect(try encoded(false) == "false")
    #expect(try encoded(.null) == "null")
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

  @Test func escapeRegexWorksOnScalarsNotCharacters() {
    #expect(IntegrationJSON.escapeRegex(".\u{301}") == "\\.\u{301}")
    #expect(IntegrationJSON.escapeRegex("-\u{20DD}") == "\\-\u{20DD}")
  }

  @Test func parameterPlainScalars() throws {
    let source = fixedSource()
    #expect(try IntegrationJSON.parameter("plain", at: .header, examples: source) == #"{"value":"plain"}"#)
    #expect(try IntegrationJSON.parameter("plain", at: .path, examples: source) == "plain")
    #expect(try IntegrationJSON.parameter(#"a"b\c"#, at: .header, examples: source) == #"{"value":"a\"b\\c"}"#)
    #expect(try IntegrationJSON.parameter(12, at: .query, examples: source) == #"{"value":"12"}"#)
    #expect(try IntegrationJSON.parameter(1.5, at: .query, examples: source) == #"{"value":"1.5"}"#)
    #expect(try IntegrationJSON.parameter(.decimal(decimal("1.25")), at: .path, examples: source) == "1.25")
    #expect(try IntegrationJSON.parameter(true, at: .header, examples: source) == #"{"value":"true"}"#)
    #expect(try IntegrationJSON.parameter(.null, at: .query, examples: source) == nil)
  }

  @Test(arguments: [ParameterLocation.header, .query, .path])
  func parameterRejectsArraysAndObjects(location: ParameterLocation) {
    let source = fixedSource()
    #expect(throws: IntegrationJSONError.self) { try IntegrationJSON.parameter([1, 2], at: location, examples: source) }
    #expect(throws: IntegrationJSONError.self) { try IntegrationJSON.parameter(["a": 1], at: location, examples: source) }
  }

  @Test func encodedParameterReadsTheExampleOfAMatcherOrGenerator() throws {
    let source = fixedSource()
    func example(_ value: PactValue, at location: ParameterLocation) throws -> String? {
      try IntegrationJSON.encodedParameter(value, at: location, examples: source).matcherExample
    }
    #expect(try example(.integerLike(5), at: .header) == "5")
    #expect(try example(.like(1), at: .header) == "1")
    #expect(try example(.regex(".*", example: ""), at: .path) == "")
    #expect(try example(.randomInt(min: 1, max: 9), at: .path) == "1")
    #expect(try example("/a", at: .path) == nil)
    #expect(try example("a", at: .header) == nil)
    let matchNull = try IntegrationJSON.encodedParameter(.matchNull(), at: .query, examples: source)
    #expect(matchNull.text != nil)
    #expect(matchNull.matcherExample == nil)
    let nothing = try IntegrationJSON.encodedParameter(.null, at: .query, examples: source)
    #expect(nothing.text == nil)
    #expect(nothing.matcherExample == nil)
  }

  @Test func parameterRejectsNonFiniteNumbers() {
    let source = fixedSource()
    #expect(throws: IntegrationJSONError.nonFiniteNumber) {
      try IntegrationJSON.parameter(.double(.nan), at: .query, examples: source)
    }
  }

  @Test func exampleStripsMatchers() throws {
    let value: PactValue = ["a": .like(1), "b": .eachLike(.integerLike(2), count: 2)]
    #expect(try IntegrationJSON.example(value, examples: fixedSource()) == #"{"a":1,"b":[2,2]}"#)
  }

  @Test func bodyAndExampleShareOneEncode() throws {
    let counter = Counter()
    let source = ExampleSource(nextInt: { $0.lowerBound + 7 + counter.next() })
    let pair = try IntegrationJSON.bodyAndExample(["v": .randomInt(min: 0, max: 100)], examples: source)
    let body = try TestJSON.parse(pair.body)
    let example = try TestJSON.parse(pair.example)
    #expect(body["v"]?["value"]?.number == 7)
    #expect(example["v"]?.number == 7)
  }

  @Test func dateExamplesUseUTCByDefault() throws {
    let source = ExampleSource(now: { Date(timeIntervalSince1970: 1_600_000_000) })
    #expect(try parsed(.randomDateTime(), using: source)["value"]?.string == "2020-09-13T12:26:40Z")
    #expect(source.timeZone == .gmt)
  }

  @Test func systemExampleSourceShapes() {
    let source = ExampleSource()
    #expect((1...3).contains(source.nextInt(1...3)))
    #expect(source.randomString(count: 5, from: "ab").count == 5)
    #expect(source.randomString(count: 0, from: "ab").isEmpty)
    #expect(source.randomString(count: 3, from: "").isEmpty)
    #expect((try? source.string(matchingRegex: "x").get()) == nil)
    let custom = ExampleSource(timeZone: .gmt, regexExample: { _ in .success("from-core") })
    #expect((try? custom.string(matchingRegex: "x").get()) == "from-core")
    #expect(custom.timeZone == .gmt)
    #expect(source.randomString(count: 4, from: "x") == "xxxx")
    _ = source.uuid()
    _ = source.randomBool()
  }
}

@Suite("IntegrationJSON invalid arguments", .timeLimit(.minutes(2)))
struct InvalidArgumentTests {
  @Test(arguments: [ParameterLocation.header, .query, .path])
  func matchersWithArrayOrObjectValuesAreNotParameterValues(location: ParameterLocation) {
    for value in [PactValue.eachLike("v"), .like(["a"]), .eachKeyLike(["k": "v"])] {
      #expect(throws: IntegrationJSONError.self) {
        try IntegrationJSON.parameter(value, at: location, examples: fixedSource())
      }
    }
  }

  @Test(arguments: [ParameterLocation.header, .path])
  func nullIsNotAHeaderOrPathValue(location: ParameterLocation) {
    #expect(throws: IntegrationJSONError.self) {
      try IntegrationJSON.parameter(.null, at: location, examples: fixedSource())
    }
  }

  @Test(arguments: [ParameterLocation.header, .path])
  func matchersWithANullValueAreNotHeaderOrPathValues(location: ParameterLocation) {
    for value in [PactValue.matchNull(), .equalTo(.null), .like(.null)] {
      #expect(throws: IntegrationJSONError.self) {
        try IntegrationJSON.parameter(value, at: location, examples: fixedSource())
      }
    }
  }

  @Test func aMatcherWithANullValueIsAllowedForAQuery() throws {
    let text = try IntegrationJSON.parameter(.matchNull(), at: .query, examples: fixedSource())
    #expect(text == #"{"pact:matcher:type":"null","value":null}"#)
  }

  @Test func nullIsNoValueForAQuery() throws {
    #expect(try IntegrationJSON.parameter(.null, at: .query, examples: fixedSource()) == nil)
  }

  @Test func objectMembersGetExamplesInKeyOrder() throws {
    let members: [String: PactValue] = [
      "c": .randomInt(min: 0, max: 100), "a": .randomInt(min: 0, max: 100), "b": .randomInt(min: 0, max: 100),
      "é": .randomInt(min: 0, max: 100), "B": .randomInt(min: 0, max: 100),
    ]
    for value in [PactValue.object(members), .eachKeyLike(members)] {
      for _ in 0..<10 {
        let counter = Counter()
        let source = ExampleSource(nextInt: { $0.lowerBound + counter.next() })
        let json = try parsed(value, using: source)
        let object = (json["value"] ?? json)
        let numbers = ["B", "a", "b", "c", "é"].map { object[$0]?["value"]?.number }
        #expect(numbers == [0, 1, 2, 3, 4])
      }
    }
  }

  @Test func randomStringClampsAnOutOfRangeIndex() {
    let source = ExampleSource(nextInt: { _ in 99 })
    #expect(source.randomString(count: 3, from: "ab") == "bbb")
    let negative = ExampleSource(nextInt: { _ in -5 })
    #expect(negative.randomString(count: 2, from: "ab") == "aa")
  }

  @Test(arguments: invalidCases)
  func invalidArgumentsThrowAndNameTheConstructor(_ invalid: InvalidCase) {
    let error = #expect(throws: IntegrationJSONError.self) { try encoded(invalid.value) }
    guard case .invalidArgument(let message)? = error else {
      Issue.record("expected invalidArgument, got \(String(describing: error))")
      return
    }
    #expect(message.contains(invalid.constructor))
    if let fragment = invalid.fragment {
      #expect(message.contains(fragment), "the message should contain \(fragment): \(message)")
    }
  }

  @Test func parameterEncodesMatchersAndGenerators() throws {
    let source = fixedSource()
    let matcher = try IntegrationJSON.parameter(.like("x"), at: .header, examples: source)
    #expect(matcher == #"{"pact:matcher:type":"type","value":"x"}"#)
    let integer = try IntegrationJSON.parameter(.integerLike(42), at: .header, examples: source)
    #expect(integer == #"{"pact:matcher:type":"integer","value":"42"}"#)
    let decimalText = try IntegrationJSON.parameter(.decimalLike(12.5), at: .header, examples: source)
    #expect(decimalText == #"{"pact:matcher:type":"decimal","value":"12.5"}"#)
    let whole = try IntegrationJSON.parameter(.decimalLike(12.0), at: .query, examples: source)
    #expect(whole == #"{"pact:matcher:type":"decimal","value":"12.0"}"#)
    let generator = try IntegrationJSON.parameter(.randomBool(), at: .query, examples: source)
    #expect(generator == #"{"pact:generator:type":"RandomBoolean","pact:matcher:type":"boolean","value":"true"}"#)
  }

  @Test func parameterReportsInvalidArguments() {
    #expect(throws: IntegrationJSONError.self) {
      try IntegrationJSON.parameter(.randomInt(min: 2, max: 1), at: .query, examples: fixedSource())
    }
  }
}

struct InvalidCase: Sendable, CustomTestStringConvertible {
  let constructor: String
  let value: PactValue
  /// Text that the message must contain, such as the offending run of a date format.
  var fragment: String? = nil
  var testDescription: String { constructor }
}

let invalidCases: [InvalidCase] = [
  InvalidCase(constructor: "randomInt", value: .randomInt(min: 5, max: 3)),
  InvalidCase(constructor: "randomDecimal", value: .randomDecimal(digits: 0)),
  InvalidCase(constructor: "randomHexadecimal", value: .randomHexadecimal(digits: 0)),
  InvalidCase(constructor: "randomString", value: .randomString(size: -1)),
  InvalidCase(constructor: "eachLike", value: .eachLike("a", min: -1)),
  InvalidCase(constructor: "eachLike", value: .eachLike("a", max: 0)),
  InvalidCase(constructor: "eachLike", value: .eachLike("a", count: -1)),
  InvalidCase(constructor: "eachLike", value: .eachLike("a", count: 1001)),
  InvalidCase(constructor: "randomDecimal", value: .randomDecimal(digits: 10), fragment: "digits 10 is above 9"),
  InvalidCase(constructor: "eachLike", value: .eachLike("a", min: 5, max: 3), fragment: "min 5 is greater than max 3"),
  InvalidCase(constructor: "eachLike", value: .eachLike("a", min: 1001)),
  InvalidCase(constructor: "includes", value: .includes([])),
  InvalidCase(constructor: "oneOf", value: .oneOf([])),
  InvalidCase(constructor: "oneOf", value: .oneOf([.array([1])])),
  InvalidCase(constructor: "oneOf", value: .oneOf([.null])),
  InvalidCase(constructor: "like", value: .like([.integerLike(1), .like("a")])),
  InvalidCase(constructor: "equalTo", value: .equalTo([.integerLike(1), "a"])),
  InvalidCase(constructor: "randomString", value: .randomString(size: 65_536)),
  InvalidCase(constructor: "randomHexadecimal", value: .randomHexadecimal(digits: 65_536)),
  InvalidCase(constructor: "randomInt", value: .randomInt(min: .max, max: .max)),
  InvalidCase(constructor: "randomDate", value: .randomDate(format: ""), fragment: "empty"),
  InvalidCase(constructor: "randomDate", value: .randomDate(format: "yyyy-MM-dd zzzz"), fragment: "zzzz"),
  InvalidCase(constructor: "randomDate", value: .randomDate(format: "yyyy-DDDD"), fragment: "DDDD"),
  InvalidCase(constructor: "randomDate", value: .randomDate(format: "yyyy-DDD"), fragment: "DDD"),
  InvalidCase(constructor: "randomDate", value: .randomDate(format: "yyyy-'W'ww"), fragment: "ww"),
  InvalidCase(constructor: "randomDate", value: .randomDate(format: "YYYY-MM-dd"), fragment: "\"YYYY\""),
  InvalidCase(constructor: "randomDate", value: .randomDate(format: "YYYY-MM-dd"), fragment: "; use y"),
  InvalidCase(constructor: "randomDate", value: .randomDate(format: "yyyy-MM-dd e"), fragment: "\"e\""),
  InvalidCase(constructor: "randomDate", value: .randomDate(format: "yyyy-MM-dd e"), fragment: "use E or EEEE"),
  InvalidCase(constructor: "randomDate", value: .randomDate(format: "c yyyy"), fragment: "\"c\""),
  InvalidCase(constructor: "randomDate", value: .randomDate(format: "c yyyy"), fragment: "use E or EEEE"),
  InvalidCase(constructor: "randomDate", value: .randomDate(format: "yyyy-MM-dd HH:mm"), fragment: "HH"),
  InvalidCase(constructor: "randomDate", value: .randomDate(format: "yyyy-MM-ddZ"), fragment: "\"Z\""),
  InvalidCase(constructor: "randomTime", value: .randomTime(format: "kkk:mm"), fragment: "kkk"),
  InvalidCase(constructor: "randomTime", value: .randomTime(format: "kk:mm"), fragment: "kk"),
  InvalidCase(constructor: "randomTime", value: .randomTime(format: "K:mm a"), fragment: "\"K\""),
  InvalidCase(constructor: "randomTime", value: .randomTime(format: "HH:mm:ss.S"), fragment: "\"S\""),
  InvalidCase(constructor: "randomTime", value: .randomTime(format: "HH:mm:ss.SSSS"), fragment: "SSSS"),
  InvalidCase(constructor: "randomTime", value: .randomTime(format: "yyyy HH:mm"), fragment: "yyyy"),
  InvalidCase(
    constructor: "randomDateTime", value: .randomDateTime(format: "yyyy-MM-dd'T'HH:mm:ssZZZZZ"), fragment: "ZZZZZ"),
  InvalidCase(constructor: "randomDateTime", value: .randomDateTime(format: "yyyy-MM-dd'T'HH:mmX"), fragment: "\"X\""),
  InvalidCase(constructor: "randomDate", value: .randomDate(format: "y-MM-dd"), fragment: "\"y\""),
  InvalidCase(constructor: "randomDate", value: .randomDate(format: "uu-MM-dd"), fragment: "uu"),
  InvalidCase(constructor: "randomDate", value: .randomDate(format: "yyyyyy-MM-dd"), fragment: "yyyyyy"),
  InvalidCase(constructor: "randomDate", value: .randomDate(format: "QQQ yyyy"), fragment: "QQQ"),
  InvalidCase(constructor: "randomDate", value: .randomDate(format: "yyyy-MM-dd 'T"), fragment: "'T"),
  InvalidCase(
    constructor: "dateTime", value: .dateTime(format: "www yyyy", example: Date(timeIntervalSince1970: 0)),
    fragment: "www"),
  InvalidCase(
    constructor: "dateTimeExpression", value: .dateTimeExpression("today", format: "yyyy-MM-dd 2"), fragment: "\"2\""),
  InvalidCase(constructor: "eachKeyLike", value: .eachKeyLike([:])),
  InvalidCase(constructor: "eachKeyLike", value: .eachKeyLike(["k": [.integerLike(1), "a"]])),
  InvalidCase(constructor: "fromProviderState", value: .fromProviderState("${x}", example: [.like(1), 2])),
]

/// A thread-safe counter for a stateful example source.
final class Counter: Sendable {
  private let state = OSAllocatedUnfairLock(initialState: 0)

  func next() -> Int {
    state.withLock { value in
      defer { value += 1 }
      return value
    }
  }
}
