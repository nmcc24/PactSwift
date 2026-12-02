import Foundation
import PactSwift
import Testing

@Suite("RandomInt", .timeLimit(.minutes(2)))
struct RandomIntTests {
  @Test("testRandomIntExampleGenerator")
  func exampleIsAnIntInRange() throws {
    for source in allExampleSources() {
      let json = try parsed(.randomInt(min: -4231, max: 64210), using: source)
      let value = try #require(json["value"]?.number)
      #expect(value == value.rounded())
      #expect((-4231...64210).contains(Int(value)))
      #expect(json.keys == ["min", "max", "pact:generator:type", "pact:matcher:type", "value"])
      #expect(json["pact:generator:type"]?.string == "RandomInt")
      #expect(json["pact:matcher:type"]?.string == "integer")
    }
    #expect(try encoded(.randomInt(min: 10, max: 99)) == #"{"max":99,"min":10,"pact:generator:type":"RandomInt","pact:matcher:type":"integer","value":10}"#)
  }

  @Test("testRandomInt_SetsRules")
  func setsRules() throws {
    let json = try parsed(.randomInt(min: -4231, max: 2147483647))
    #expect(json["min"]?.number == -4231)
    #expect(json["max"]?.number == 2147483647)
  }

  @Test func defaultsSpanTheInt32Range() throws {
    let json = try parsed(.randomInt())
    #expect(json["min"]?.number == 0)
    #expect(json["max"]?.number == 2147483647)
  }

  @Test func randomIntTakesInt32() throws {
    let make: (Int32, Int32, GeneratorVerification) -> PactValue = PactValue.randomInt
    #expect(try encoded(make(.min, .max, .byType)).contains("-2147483648"))
    let json = try parsed(make(.min, .max, .byType))
    #expect(json["min"]?.number == -2_147_483_648)
    #expect(json["max"]?.number == 2_147_483_647)
  }
}
