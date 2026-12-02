import Foundation
import PactSwift
import Testing

@Suite("RandomDate", .timeLimit(.minutes(2)))
struct RandomDateTests {
  @Test("testRandomDate")
  func defaultFormatIsExplicit() throws {
    for source in allExampleSources() {
      let json = try parsed(.randomDate(), using: source)
      #expect(json["pact:generator:type"]?.string == "Date")
      #expect(json["pact:matcher:type"]?.string == "date")
      #expect(json["format"]?.string == "yyyy-MM-dd")
      let value = try #require(json["value"]?.string)
      #expect(exampleFormatter("yyyy-MM-dd", timeZone: source.timeZone).date(from: value) != nil)
    }
    #expect(try encoded(.randomDate()) == #"{"format":"yyyy-MM-dd","pact:generator:type":"Date","pact:matcher:type":"date","value":"2020-09-13"}"#)
  }

  @Test("testRandomDate_WithFormat")
  func formattedExampleParsesWithTheFormat() throws {
    let format = "dd-MM-yyyy"
    for source in allExampleSources() {
      let json = try parsed(.randomDate(format: format), using: source)
      let value = try #require(json["value"]?.string)
      #expect(exampleFormatter(format, timeZone: source.timeZone).date(from: value) != nil)
    }
    #expect(try encoded(.randomDate(format: format)) == #"{"format":"dd-MM-yyyy","pact:generator:type":"Date","pact:matcher:type":"date","value":"13-09-2020"}"#)
  }

  @Test("testRandomDate_SetsRules")
  func setsRules() throws {
    #expect(try parsed(.randomDate(format: "dd-MM-yyyy"))["format"]?.string == "dd-MM-yyyy")
  }
}
