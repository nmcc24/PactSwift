import Foundation
import PactSwift
import Testing

@Suite("RandomString")
struct RandomStringTests {
  private let pattern = #"\d{1,2}/\d{1,2}"#

  @Test("testRandomString")
  func defaultHasTwentyCharacters() throws {
    for source in allExampleSources() {
      let json = try parsed(.randomString(), using: source)
      #expect(json["size"]?.number == 20)
      #expect(json["pact:generator:type"]?.string == "RandomString")
      #expect(json["pact:matcher:type"]?.string == "regex")
      #expect(json["regex"]?.string == #"^[\s\S]*$"#)
      let value = try #require(json["value"]?.string)
      #expect(value.count == 20)
      #expect(matches(value, regex: "[a-zA-Z0-9]+"))
    }
    #expect(try encoded(.randomString(size: 12)) == #"{"pact:generator:type":"RandomString","pact:matcher:type":"regex","regex":"^[\\s\\S]*$","size":12,"value":"aaaaaaaaaaaa"}"#)
  }

  @Test("testRandomString_WithSize")
  func sizeOfManyCharacters() throws {
    for source in allExampleSources() {
      let json = try parsed(.randomString(size: 1145), using: source)
      #expect(json["size"]?.number == 1145)
      #expect(json["value"]?.string?.count == 1145)
    }
  }

  @Test("testRandomRegex")
  func regexGenerator() throws {
    let fixed = FixedExampleSource(regexExamples: [pattern: "12/3"])
    let system = SystemExampleSource(regexExample: { _ in "12/3" })
    for source in [fixed as any ExampleSource, system] {
      let json = try parsed(.randomString(regex: pattern), using: source)
      #expect(json["pact:generator:type"]?.string == "Regex")
      #expect(json["regex"]?.string == pattern)
      #expect(json["value"]?.string == "12/3")
    }
    #expect(try encoded(.randomString(regex: #"\d{3}"#)) == #"{"pact:generator:type":"Regex","pact:matcher:type":"regex","regex":"\\d{3}","value":"123"}"#)
  }

  @Test("testRandomString_SetsSizeRules")
  func setsSizeRules() throws {
    #expect(try parsed(.randomString(size: 20))["size"]?.number == 20)
  }

  @Test("testRandomString_SetsRegexRules")
  func setsRegexRules() throws {
    let source = FixedExampleSource(regexExamples: [pattern: "1/2"])
    #expect(try parsed(.randomString(regex: pattern), using: source)["regex"]?.string == pattern)
  }

  @Test func regexExampleIsUnavailableWithoutTheCore() {
    #expect(throws: IntegrationJSONError.regexExampleUnavailable(pattern: "[a-z]+")) {
      try encoded(.randomString(regex: "[a-z]+"), using: SystemExampleSource())
    }
  }
}
