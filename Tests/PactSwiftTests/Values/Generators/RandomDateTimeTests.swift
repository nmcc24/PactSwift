import Foundation
import PactSwift
import Testing

@Suite("RandomDateTime")
struct RandomDateTimeTests {
  @Test("testRandomDateTime")
  func isoExampleWithoutAFormatKey() throws {
    for source in allExampleSources() {
      let json = try parsed(.randomDateTime(), using: source)
      #expect(json["pact:generator:type"]?.string == "DateTime")
      #expect(json["pact:matcher:type"]?.string == "timestamp")
      #expect(json["format"] == nil)
      let formatter = ISO8601DateFormatter()
      formatter.formatOptions = [.withInternetDateTime]
      #expect(formatter.date(from: try #require(json["value"]?.string)) != nil)
    }
    #expect(try encoded(.randomDateTime()) == #"{"pact:generator:type":"DateTime","pact:matcher:type":"timestamp","value":"2020-09-13T12:26:40Z"}"#)
  }

  @Test("testRandomDateTime_WithFormat")
  func formattedExampleParsesWithTheFormat() throws {
    let format = "yyyy-MM-dd HH:mm"
    for source in allExampleSources() {
      let json = try parsed(.randomDateTime(format: format), using: source)
      let value = try #require(json["value"]?.string)
      #expect(exampleFormatter(format, timeZone: source.timeZone).date(from: value) != nil)
    }
    #expect(try encoded(.randomDateTime(format: format)) == #"{"format":"yyyy-MM-dd HH:mm","pact:generator:type":"DateTime","pact:matcher:type":"timestamp","value":"2020-09-13 12:26"}"#)
  }

  @Test("testRandomDateTime_SetsRules")
  func setsRules() throws {
    #expect(try parsed(.randomDateTime(format: "yyyy-MM-dd"))["format"]?.string == "yyyy-MM-dd")
  }
}
