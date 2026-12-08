import Foundation
import PactSwift
import Testing

/// One of the 12 generators, with the keys it writes besides the three common ones.
struct GeneratorCase: Sendable, CustomTestStringConvertible {
  let name: String
  let make: @Sendable (PactValue.GeneratorVerification) -> PactValue
  /// Generator attributes, kept under `.exactExample`. For the `Regex` generator this includes `regex`.
  let attributes: Set<String>
  /// The matcher-only `regex`, dropped under `.exactExample`.
  let hasMatcherRegex: Bool

  var testDescription: String { name }

  static let all: [GeneratorCase] = [
    GeneratorCase(name: "randomInt", make: { .randomInt(min: 1, max: 9, verification: $0) }, attributes: ["min", "max"], hasMatcherRegex: false),
    GeneratorCase(name: "randomDecimal", make: { .randomDecimal(verification: $0) }, attributes: ["digits"], hasMatcherRegex: false),
    GeneratorCase(name: "randomHexadecimal", make: { .randomHexadecimal(verification: $0) }, attributes: ["digits"], hasMatcherRegex: true),
    GeneratorCase(name: "randomString(size:)", make: { .randomString(verification: $0) }, attributes: ["size"], hasMatcherRegex: true),
    GeneratorCase(name: "randomString(regex:example:)", make: { .randomString(regex: #"\d{3}"#, example: "456", verification: $0) }, attributes: ["regex"], hasMatcherRegex: false),
    GeneratorCase(name: "randomUUID", make: { .randomUUID(verification: $0) }, attributes: ["format"], hasMatcherRegex: true),
    GeneratorCase(name: "randomBool", make: { .randomBool(verification: $0) }, attributes: [], hasMatcherRegex: false),
    GeneratorCase(name: "randomDate", make: { .randomDate(format: "dd-MM-yyyy", verification: $0) }, attributes: ["format"], hasMatcherRegex: false),
    GeneratorCase(name: "randomTime", make: { .randomTime(format: "HH:mm", verification: $0) }, attributes: ["format"], hasMatcherRegex: false),
    GeneratorCase(name: "randomDateTime", make: { .randomDateTime(format: "yyyy-MM-dd", verification: $0) }, attributes: ["format"], hasMatcherRegex: false),
    GeneratorCase(name: "dateTime", make: { .dateTime(format: "yyyy-MM-dd", example: Date(timeIntervalSince1970: 0), verification: $0) }, attributes: ["format"], hasMatcherRegex: false),
    GeneratorCase(name: "dateTimeExpression", make: { .dateTimeExpression("today", format: "yyyy-MM-dd", verification: $0) }, attributes: ["expression", "format"], hasMatcherRegex: false),
  ]
}

@Suite("GeneratorVerification", .timeLimit(.minutes(2)))
struct GeneratorVerificationTests {
  private let common: Set<String> = ["pact:generator:type", "pact:matcher:type", "value"]

  @Test func coversAllTwelveGenerators() {
    #expect(GeneratorCase.all.count == 12)
  }

  @Test func defaultsToByType() throws {
    #expect(try encoded(.randomInt(min: 1, max: 9)) == encoded(.randomInt(min: 1, max: 9, verification: .byType)))
  }

  @Test(arguments: GeneratorCase.all)
  func byTypeNeverEmitsTheTypeMatcher(_ generator: GeneratorCase) throws {
    let json = try parsed(generator.make(.byType))
    let matcher = try #require(json["pact:matcher:type"]?.string)
    #expect(matcher != "type")
    #expect(matcher != "equality")
    var expected = common.union(generator.attributes)
    if generator.hasMatcherRegex { expected.insert("regex") }
    #expect(json.keys == expected)
  }

  @Test(arguments: GeneratorCase.all)
  func exactExampleEmitsEqualityAndKeepsTheAttributes(_ generator: GeneratorCase) throws {
    let json = try parsed(generator.make(.exactExample))
    #expect(json["pact:matcher:type"]?.string == "equality")
    #expect(json.keys == common.union(generator.attributes))
  }

  @Test(arguments: GeneratorCase.all)
  func atPathTheDefaultAlsoEmitsEquality(_ generator: GeneratorCase) throws {
    let text = try #require(try IntegrationJSON.parameter(generator.make(.byType), at: .path, examples: fixedSource()))
    let json = try TestJSON.parse(text)
    #expect(json["pact:matcher:type"]?.string == "equality")
    #expect(json.keys == common.union(generator.attributes))
  }

  @Test(arguments: [ParameterLocation.header, .query])
  func inHeadersAndQueriesTheDefaultKeepsItsMatcher(location: ParameterLocation) throws {
    let text = try #require(try IntegrationJSON.parameter(.randomUUID(), at: location, examples: fixedSource()))
    #expect(try TestJSON.parse(text)["pact:matcher:type"]?.string == "regex")
  }

  @Test func exactExampleKeepsTheRegexOfTheRegexGenerator() throws {
    let text = try encoded(.randomString(regex: #"\d{3}"#, example: "456", verification: .exactExample))
    #expect(text == #"{"pact:generator:type":"Regex","pact:matcher:type":"equality","regex":"\\d{3}","value":"456"}"#)
  }

  @Test func exactExampleDropsTheMatcherRegexOfAUUID() throws {
    let text = try encoded(.randomUUID(format: .simple, verification: .exactExample))
    #expect(text == #"{"format":"simple","pact:generator:type":"Uuid","pact:matcher:type":"equality","value":"00000000000040008000000000000000"}"#)
  }
}
