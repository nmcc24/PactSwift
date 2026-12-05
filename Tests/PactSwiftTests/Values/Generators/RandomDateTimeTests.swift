import Foundation
import PactSwift
import Testing

/// The examples are 2000-02-03T16:05:06.5Z formatted in UTC.
@Suite("RandomDateTime", .timeLimit(.minutes(2)))
struct RandomDateTimeTests {
  @Test("testRandomDateTime")
  func defaultFormatIsExplicit() throws {
    let json = try parsed(.randomDateTime())
    #expect(json["pact:generator:type"]?.string == "DateTime")
    #expect(json["pact:matcher:type"]?.string == "timestamp")
    #expect(json["format"]?.string == "yyyy-MM-dd'T'HH:mm:ssXXX")
    #expect(json["value"]?.string == "2000-02-03T16:05:06Z")
    #expect(try encoded(.randomDateTime()) == #"{"format":"yyyy-MM-dd'T'HH:mm:ssXXX","pact:generator:type":"DateTime","pact:matcher:type":"timestamp","value":"2000-02-03T16:05:06Z"}"#)
  }

  @Test("testRandomDateTime_WithFormat")
  func formattedExampleUsesTheFormat() throws {
    #expect(try encoded(.randomDateTime(format: "yyyy-MM-dd HH:mm")) == #"{"format":"yyyy-MM-dd HH:mm","pact:generator:type":"DateTime","pact:matcher:type":"timestamp","value":"2000-02-03 16:05"}"#)
  }

  @Test(arguments: [
    ("EEEE, MMM d, yyyy h:mm a", "Thursday, Feb 3, 2000 4:05 PM"),
    ("yyyy-MM-dd'T'HH:mm:ss.SSSxxx", "2000-02-03T16:05:06.500+00:00"),
    ("G yyyyy", "AD 02000"),
  ])
  func dateAndTimeLettersCombine(format: String, expected: String) throws {
    #expect(try parsed(.randomDateTime(format: format))["value"]?.string == expected)
  }

  @Test("testRandomDateTime_SetsRules")
  func setsRules() throws {
    #expect(try parsed(.randomDateTime(format: "yyyy-MM-dd"))["format"]?.string == "yyyy-MM-dd")
  }
}
