import Foundation
import PactSwift
import Testing

/// The examples are 2000-02-03T16:05:06.5Z formatted in UTC.
@Suite("RandomTime", .timeLimit(.minutes(2)))
struct RandomTimeTests {
  @Test("testRandomTime")
  func defaultFormatIsExplicit() throws {
    let json = try parsed(.randomTime())
    #expect(json["pact:generator:type"]?.string == "Time")
    #expect(json["pact:matcher:type"]?.string == "time")
    #expect(json["format"]?.string == "HH:mm:ssXXX")
    #expect(json["value"]?.string == "16:05:06Z")
    #expect(try encoded(.randomTime()) == #"{"format":"HH:mm:ssXXX","pact:generator:type":"Time","pact:matcher:type":"time","value":"16:05:06Z"}"#)
  }

  @Test("testRandomTime_WithFormat")
  func formattedExampleUsesTheFormat() throws {
    #expect(try encoded(.randomTime(format: "HH:mm")) == #"{"format":"HH:mm","pact:generator:type":"Time","pact:matcher:type":"time","value":"16:05"}"#)
  }

  @Test(arguments: [
    ("a", "PM"), ("hh", "04"), ("h", "4"), ("HH", "16"), ("mm", "05"), ("ss", "06"), ("SSS", "500"),
    ("XXX", "Z"), ("Z", "+0000"), ("xxx", "+00:00"),
  ])
  func eachTimeLetterShowsItsField(format: String, expected: String) throws {
    #expect(try parsed(.randomTime(format: format))["value"]?.string == expected)
  }

  @Test("testRandomTime_SetsRules")
  func setsRules() throws {
    #expect(try parsed(.randomTime(format: "HH:mm"))["format"]?.string == "HH:mm")
  }
}
