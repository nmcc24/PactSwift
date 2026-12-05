import Foundation
import PactSwift
import Testing

/// The examples are 2000-02-03T16:05:06.5Z, a Thursday, formatted in UTC.
@Suite("RandomDate", .timeLimit(.minutes(2)))
struct RandomDateTests {
  @Test("testRandomDate")
  func defaultFormatIsExplicit() throws {
    let json = try parsed(.randomDate())
    #expect(json["pact:generator:type"]?.string == "Date")
    #expect(json["pact:matcher:type"]?.string == "date")
    #expect(json["format"]?.string == "yyyy-MM-dd")
    #expect(json["value"]?.string == "2000-02-03")
    #expect(try encoded(.randomDate()) == #"{"format":"yyyy-MM-dd","pact:generator:type":"Date","pact:matcher:type":"date","value":"2000-02-03"}"#)
  }

  @Test("testRandomDate_WithFormat")
  func formattedExampleUsesTheFormat() throws {
    #expect(try encoded(.randomDate(format: "dd-MM-yyyy")) == #"{"format":"dd-MM-yyyy","pact:generator:type":"Date","pact:matcher:type":"date","value":"03-02-2000"}"#)
  }

  @Test(arguments: [
    ("EEEE", "Thursday"), ("EEE", "Thu"), ("MMM", "Feb"), ("MMMM", "February"), ("M", "2"), ("d", "3"),
    ("G", "AD"), ("yyyyy", "02000"), ("yy", "00"), ("yyyy-MM-dd", "2000-02-03"),
  ])
  func eachDateLetterShowsItsField(format: String, expected: String) throws {
    #expect(try parsed(.randomDate(format: format))["value"]?.string == expected)
  }

  @Test("testRandomDate_SetsRules")
  func setsRules() throws {
    #expect(try parsed(.randomDate(format: "dd-MM-yyyy"))["format"]?.string == "dd-MM-yyyy")
  }
}
