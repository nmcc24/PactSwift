import Foundation
import PactSwift
import Testing

@Suite("DateTime", .timeLimit(.minutes(2)))
struct DateTimeTests {
  @Test("testDateTimeExampleGenerator")
  func exampleIsTheGivenDateFormatted() throws {
    let date = Date(timeIntervalSince1970: 1_600_000_000)
    let format = "yyyy-MM-dd HH:mm"
    for source in allExampleSources() {
      let json = try parsed(.dateTime(format: format, example: date), using: source)
      #expect(json["pact:generator:type"]?.string == "DateTime")
      #expect(json["pact:matcher:type"]?.string == "timestamp")
      #expect(json["format"]?.string == format)
      let formatter = exampleFormatter(format, timeZone: source.timeZone)
      let value = try #require(json["value"]?.string)
      let parsedDate = try #require(formatter.date(from: value))
      #expect(formatter.string(from: parsedDate) == formatter.string(from: date))
    }
    let text = try encoded(.dateTime(format: "yyyy-MM-dd", example: date))
    #expect(text == #"{"format":"yyyy-MM-dd","pact:generator:type":"DateTime","pact:matcher:type":"timestamp","value":"2020-09-13"}"#)
  }

  @Test("testDateTimeExpressionExampleGenerator")
  func expressionAndFormatKeys() throws {
    let format = "dd.MM.yyyy HH:mm:ss"
    for source in allExampleSources() {
      let json = try parsed(.dateTimeExpression("tomorrow 5pm", format: format), using: source)
      #expect(json["expression"]?.string == "tomorrow 5pm")
      #expect(json["format"]?.string == format)
      #expect(json["pact:generator:type"]?.string == "DateTime")
      let value = try #require(json["value"]?.string)
      #expect(exampleFormatter(format, timeZone: source.timeZone).date(from: value) != nil)
    }
    let text = try encoded(.dateTimeExpression("tomorrow 5pm", format: format))
    #expect(text == #"{"expression":"tomorrow 5pm","format":"dd.MM.yyyy HH:mm:ss","pact:generator:type":"DateTime","pact:matcher:type":"timestamp","value":"13.09.2020 12:26:40"}"#)
  }
}
