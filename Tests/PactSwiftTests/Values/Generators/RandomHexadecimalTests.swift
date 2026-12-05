import Foundation
import PactSwift
import Testing

@Suite("RandomHexadecimal", .timeLimit(.minutes(2)))
struct RandomHexadecimalTests {
  @Test("testRandomHexadecimal")
  func defaultHasEightCharacters() throws {
    let json = try parsed(.randomHexadecimal())
    #expect(json["value"]?.string == "01234567")
    #expect(json["pact:generator:type"]?.string == "RandomHexadecimal")
    #expect(json["pact:matcher:type"]?.string == "regex")
    #expect(json["regex"]?.string == "^[0-9a-fA-F]+$")
    #expect(try encoded(.randomHexadecimal()) == #"{"digits":8,"pact:generator:type":"RandomHexadecimal","pact:matcher:type":"regex","regex":"^[0-9a-fA-F]+$","value":"01234567"}"#)
  }

  @Test("testRandomHexadecimal_WithDigits")
  func sixteenCharacters() throws {
    #expect(try parsed(.randomHexadecimal(digits: 16))["value"]?.string == "0123456789ABCDEF")
  }

  @Test(arguments: [
    (1, "0"), (8, "01234567"), (16, "0123456789ABCDEF"), (20, "0123456789ABCDEF0123"),
  ])
  func theExampleRepeatsTheDigits(digits: Int, expected: String) throws {
    #expect(try parsed(.randomHexadecimal(digits: digits))["value"]?.string == expected)
  }

  @Test("testRandomHexadecimal_SetsRules")
  func setsRules() throws {
    #expect(try parsed(.randomHexadecimal(digits: 16))["digits"]?.number == 16)
  }
}
