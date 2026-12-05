import Foundation
import PactSwift
import Testing

@Suite("DateTime", .timeLimit(.minutes(2)))
struct DateTimeTests {
  /// `dateTime(format:example:)` writes the example it is given, formatted in UTC.
  @Test("testDateTimeExampleGenerator")
  func exampleIsTheGivenDateFormatted() throws {
    let date = Date(timeIntervalSince1970: 1_600_000_000)
    let format = "yyyy-MM-dd HH:mm"
    let json = try parsed(.dateTime(format: format, example: date))
    #expect(json["pact:generator:type"]?.string == "DateTime")
    #expect(json["pact:matcher:type"]?.string == "timestamp")
    #expect(json["format"]?.string == format)
    #expect(json["value"]?.string == "2020-09-13 12:26")
    let text = try encoded(.dateTime(format: "yyyy-MM-dd", example: date))
    #expect(text == #"{"format":"yyyy-MM-dd","pact:generator:type":"DateTime","pact:matcher:type":"timestamp","value":"2020-09-13"}"#)
  }

  /// The example of `dateTimeExpression` is the reference instant, not the expression applied to it.
  @Test("testDateTimeExpressionExampleGenerator")
  func expressionAndFormatKeys() throws {
    let format = "dd.MM.yyyy HH:mm:ss"
    let json = try parsed(.dateTimeExpression("tomorrow 5pm", format: format))
    #expect(json["expression"]?.string == "tomorrow 5pm")
    #expect(json["format"]?.string == format)
    #expect(json["pact:generator:type"]?.string == "DateTime")
    let text = try encoded(.dateTimeExpression("tomorrow 5pm", format: format))
    #expect(text == #"{"expression":"tomorrow 5pm","format":"dd.MM.yyyy HH:mm:ss","pact:generator:type":"DateTime","pact:matcher:type":"timestamp","value":"03.02.2000 16:05:06"}"#)
  }
}
