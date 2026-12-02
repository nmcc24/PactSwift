import Foundation
import PactSwift
import Testing

@Suite("RandomTime", .timeLimit(.minutes(2)))
struct RandomTimeTests {
  @Test("testRandomTime")
  func defaultFormatIsExplicit() throws {
    for source in allExampleSources() {
      let json = try parsed(.randomTime(), using: source)
      #expect(json["pact:generator:type"]?.string == "Time")
      #expect(json["pact:matcher:type"]?.string == "time")
      #expect(json["format"]?.string == "HH:mm:ssXXX")
      let value = try #require(json["value"]?.string)
      #expect(matches(value, regex: #"\d{2}:\d{2}:\d{2}(Z|[+-]\d{2}:\d{2})"#))
    }
    #expect(try encoded(.randomTime()) == #"{"format":"HH:mm:ssXXX","pact:generator:type":"Time","pact:matcher:type":"time","value":"12:26:40Z"}"#)
  }

  @Test("testRandomTime_WithFormat")
  func formattedExampleParsesWithTheFormat() throws {
    let format = "HH:mm"
    for source in allExampleSources() {
      let json = try parsed(.randomTime(format: format), using: source)
      let value = try #require(json["value"]?.string)
      #expect(exampleFormatter(format, timeZone: source.timeZone).date(from: value) != nil)
    }
    #expect(try encoded(.randomTime(format: format)) == #"{"format":"HH:mm","pact:generator:type":"Time","pact:matcher:type":"time","value":"12:26"}"#)
  }

  @Test("testRandomTime_SetsRules")
  func setsRules() throws {
    #expect(try parsed(.randomTime(format: "HH:mm"))["format"]?.string == "HH:mm")
  }
}
