import Foundation
import PactSwift
import Testing

@Suite("RandomHexadecimal", .timeLimit(.minutes(2)))
struct RandomHexadecimalTests {
  @Test("testRandomHexadecimal")
  func defaultHasEightCharacters() throws {
    for source in allExampleSources() {
      let json = try parsed(.randomHexadecimal(), using: source)
      let value = try #require(json["value"]?.string)
      #expect(value.count == 8)
      #expect(matches(value, regex: "[0-9A-F]+"))
      #expect(json["pact:generator:type"]?.string == "RandomHexadecimal")
      #expect(json["pact:matcher:type"]?.string == "regex")
      #expect(json["regex"]?.string == "^[0-9a-fA-F]+$")
    }
    #expect(try encoded(.randomHexadecimal()) == #"{"digits":8,"pact:generator:type":"RandomHexadecimal","pact:matcher:type":"regex","regex":"^[0-9a-fA-F]+$","value":"00000000"}"#)
  }

  @Test("testRandomHexadecimal_WithDigits")
  func sixteenCharacters() throws {
    for source in allExampleSources() {
      let json = try parsed(.randomHexadecimal(digits: 16), using: source)
      #expect(json["value"]?.string?.count == 16)
    }
  }

  @Test("testRandomHexadecimal_SetsRules")
  func setsRules() throws {
    #expect(try parsed(.randomHexadecimal(digits: 16))["digits"]?.number == 16)
  }
}
