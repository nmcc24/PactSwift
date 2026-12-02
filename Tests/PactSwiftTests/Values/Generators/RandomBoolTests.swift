import Foundation
import PactSwift
import Testing

@Suite("RandomBool", .timeLimit(.minutes(2)))
struct RandomBoolTests {
  @Test("testBooleanExampleGenerator")
  func exampleIsABool() throws {
    for source in allExampleSources() {
      let json = try parsed(.randomBool(), using: source)
      #expect(json["value"]?.bool != nil)
      #expect(json["pact:generator:type"]?.string == "RandomBoolean")
      #expect(json["pact:matcher:type"]?.string == "boolean")
      #expect(json.keys == ["pact:generator:type", "pact:matcher:type", "value"])
    }
    #expect(try encoded(.randomBool()) == #"{"pact:generator:type":"RandomBoolean","pact:matcher:type":"boolean","value":true}"#)
  }
}
