import Foundation
import PactSwift
import Testing

@Suite("RandomString", .timeLimit(.minutes(2)))
struct RandomStringTests {
  private let pattern = #"\d{1,2}/\d{1,2}"#

  @Test("testRandomString")
  func defaultHasTwentyCharacters() throws {
    let json = try parsed(.randomString())
    #expect(json["size"]?.number == 20)
    #expect(json["pact:generator:type"]?.string == "RandomString")
    #expect(json["pact:matcher:type"]?.string == "regex")
    #expect(json["regex"]?.string == #"^[\s\S]*$"#)
    #expect(json["value"]?.string == "abcdefghijklmnopqrst")
    #expect(try encoded(.randomString(size: 12)) == #"{"pact:generator:type":"RandomString","pact:matcher:type":"regex","regex":"^[\\s\\S]*$","size":12,"value":"abcdefghijkl"}"#)
  }

  @Test("testRandomString_WithSize")
  func sizeOfManyCharacters() throws {
    let json = try parsed(.randomString(size: 1145))
    #expect(json["size"]?.number == 1145)
    #expect(json["value"]?.string?.count == 1145)
  }

  @Test(arguments: [
    (0, ""),
    (12, "abcdefghijkl"),
    (62, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"),
    (70, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789abcdefgh"),
  ])
  func theExampleRepeatsTheAlphabet(size: Int, expected: String) throws {
    #expect(try parsed(.randomString(size: size))["value"]?.string == expected)
  }

  @Test("testRandomRegex")
  func regexGenerator() throws {
    let fixed = fixedSource(generatablePatterns: [pattern])
    let system = ExampleSource(regexExample: { _ in .success("1/1") })
    for source in [fixed, system] {
      let json = try parsed(.randomString(regex: pattern, example: "12/3"), using: source)
      #expect(json["pact:generator:type"]?.string == "Regex")
      #expect(json["regex"]?.string == pattern)
      #expect(json["value"]?.string == "12/3")
    }
    // The example is the caller's, not the one that the core generates.
    #expect(try encoded(.randomString(regex: #"\d{3}"#, example: "456")) == #"{"pact:generator:type":"Regex","pact:matcher:type":"regex","regex":"\\d{3}","value":"456"}"#)
  }

  @Test("testRandomString_SetsSizeRules")
  func setsSizeRules() throws {
    #expect(try parsed(.randomString(size: 20))["size"]?.number == 20)
  }

  @Test("testRandomString_SetsRegexRules")
  func setsRegexRules() throws {
    let source = fixedSource(generatablePatterns: [pattern])
    #expect(try parsed(.randomString(regex: pattern, example: "1/2"), using: source)["regex"]?.string == pattern)
  }

  @Test func regexExampleIsUnavailableWithoutTheCore() {
    #expect(throws: IntegrationJSONError.regexExampleNeedsCore(pattern: "[a-z]+")) {
      try encoded(.randomString(regex: "[a-z]+", example: "a"), using: ExampleSource())
    }
  }

  @Test(arguments: [PactValue.GeneratorVerification.byType, .exactExample])
  func aNULInTheExampleIsRejected(_ verification: PactValue.GeneratorVerification) {
    #expect(
      throws: IntegrationJSONError.invalidArgument(
        "randomString(regex:example:): the example contains a NUL character")
    ) {
      try encoded(.randomString(regex: #"\d{3}"#, example: "12\u{0}", verification: verification))
    }
  }

  @Test func theExampleIsWrittenVerbatimUnderAnExactExample() throws {
    let json = try parsed(.randomString(regex: #"\d{3}"#, example: "456", verification: .exactExample))
    #expect(json["value"]?.string == "456")
    #expect(json["pact:matcher:type"]?.string == "equality")
    #expect(json["regex"]?.string == #"\d{3}"#)
  }
}
