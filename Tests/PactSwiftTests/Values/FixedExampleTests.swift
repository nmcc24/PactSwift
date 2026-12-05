import Foundation
import PactFFI
import PactSwift
import Testing

/// One generator and the example it writes into the pact file, as the JSON text of its `value` member. The values
/// are literals on purpose: the table is frozen for 2.x, and a test that read the constant could not catch a change
/// to it.
struct ExampleRow: Sendable, CustomTestStringConvertible {
  let name: String
  let make: @Sendable () -> PactValue
  let value: String

  var testDescription: String { name }

  static let all: [ExampleRow] = [
    ExampleRow(name: "randomInt()", make: { .randomInt() }, value: "0"),
    ExampleRow(name: "randomInt(min: 10, max: 99)", make: { .randomInt(min: 10, max: 99) }, value: "10"),
    ExampleRow(name: "randomInt(min: -5, max: 5)", make: { .randomInt(min: -5, max: 5) }, value: "-5"),
    ExampleRow(name: "randomInt(min: 7, max: 7)", make: { .randomInt(min: 7, max: 7) }, value: "7"),
    ExampleRow(name: "randomInt(min: Int32.min)", make: { .randomInt(min: .min, max: .max) }, value: "-2147483648"),
    ExampleRow(name: "randomDecimal(digits: 1)", make: { .randomDecimal(digits: 1) }, value: "1.0"),
    ExampleRow(name: "randomDecimal(digits: 2)", make: { .randomDecimal(digits: 2) }, value: "1.2"),
    ExampleRow(name: "randomDecimal()", make: { .randomDecimal() }, value: "1.23456"),
    ExampleRow(name: "randomDecimal(digits: 9)", make: { .randomDecimal(digits: 9) }, value: "1.23456789"),
    ExampleRow(name: "randomHexadecimal()", make: { .randomHexadecimal() }, value: #""01234567""#),
    ExampleRow(name: "randomHexadecimal(digits: 16)", make: { .randomHexadecimal(digits: 16) }, value: #""0123456789ABCDEF""#),
    ExampleRow(name: "randomHexadecimal(digits: 20)", make: { .randomHexadecimal(digits: 20) }, value: #""0123456789ABCDEF0123""#),
    ExampleRow(name: "randomString()", make: { .randomString() }, value: #""abcdefghijklmnopqrst""#),
    ExampleRow(name: "randomString(size: 0)", make: { .randomString(size: 0) }, value: "\"\""),
    ExampleRow(
      name: "randomString(size: 70)", make: { .randomString(size: 70) },
      value: #""abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789abcdefgh""#),
    ExampleRow(
      name: "randomString(regex:example:)", make: { .randomString(regex: #"\d{3}"#, example: "456") },
      value: #""456""#),
    ExampleRow(name: "randomUUID()", make: { .randomUUID() }, value: #""00000000-0000-4000-8000-000000000000""#),
    ExampleRow(
      name: "randomUUID(.lowercaseHyphenated)", make: { .randomUUID(format: .lowercaseHyphenated) },
      value: #""00000000-0000-4000-8000-000000000000""#),
    ExampleRow(
      name: "randomUUID(.simple)", make: { .randomUUID(format: .simple) }, value: #""00000000000040008000000000000000""#),
    ExampleRow(
      name: "randomUUID(.urn)", make: { .randomUUID(format: .urn) },
      value: #""urn:uuid:00000000-0000-4000-8000-000000000000""#),
    ExampleRow(name: "randomBool()", make: { .randomBool() }, value: "true"),
    ExampleRow(name: "randomDate()", make: { .randomDate() }, value: #""2000-02-03""#),
    ExampleRow(name: "randomTime()", make: { .randomTime() }, value: #""16:05:06Z""#),
    ExampleRow(name: "randomDateTime()", make: { .randomDateTime() }, value: #""2000-02-03T16:05:06Z""#),
    ExampleRow(
      name: "dateTime(format:example:)",
      make: { .dateTime(format: "yyyy-MM-dd'T'HH:mm", example: Date(timeIntervalSince1970: 0)) },
      value: #""1970-01-01T00:00""#),
    ExampleRow(
      name: "dateTimeExpression(_:format:)",
      make: { .dateTimeExpression("today + 1 day", format: "yyyy-MM-dd") }, value: #""2000-02-03""#),
    // The offset letters, which the core reads and writes by its own rules, against the reference instant at UTC.
    ExampleRow(name: "randomTime(Z)", make: { .randomTime(format: "HH:mmZ") }, value: #""16:05+0000""#),
    ExampleRow(name: "randomTime(XXX)", make: { .randomTime(format: "HH:mmXXX") }, value: #""16:05Z""#),
    ExampleRow(name: "randomTime(XXXXX)", make: { .randomTime(format: "HH:mmXXXXX") }, value: #""16:05Z""#),
    ExampleRow(name: "randomTime(xxx)", make: { .randomTime(format: "HH:mmxxx") }, value: #""16:05+00:00""#),
    ExampleRow(name: "randomTime(xxxxx)", make: { .randomTime(format: "HH:mmxxxxx") }, value: #""16:05+00:00""#),
  ]
}

/// The snapshot of the fixed examples. A change to a value here changes every pact that uses the generator.
@Suite("Fixed examples", .timeLimit(.minutes(2)))
struct FixedExampleTests {
  @Test(arguments: ExampleRow.all)
  func everyKindHasItsDocumentedExample(_ row: ExampleRow) throws {
    let text = try encoded(row.make())
    // `value` is the last key: the keys are sorted, and no other key sorts after it.
    #expect(text.hasSuffix(#""value":\#(row.value)}"#), "\(text)")
  }

  /// A tree with every kind, so that a source that holds state or the clock would show.
  private static let everyKind: [PactValue] = ExampleRow.all.map { $0.make() }

  @Test func encodingTwiceIsByteIdentical() throws {
    var members: [String: PactValue] = [:]
    for (index, value) in Self.everyKind.enumerated() { members["k\(index)"] = value }
    let body = PactValue.object(members)

    let first = fixedSource()
    let second = fixedSource()
    #expect(try IntegrationJSON.body(body, examples: first) == IntegrationJSON.body(body, examples: second))
    #expect(try IntegrationJSON.body(body, examples: first) == IntegrationJSON.body(body, examples: first))
    for location in [ParameterLocation.header, .query] {
      for value in Self.everyKind {
        let one = try IntegrationJSON.parameter(value, at: location, examples: first)
        let two = try IntegrationJSON.parameter(value, at: location, examples: second)
        #expect(one == two)
      }
    }
  }

  /// 2.0.0-beta.1 wrote a different random example for the request and for the response of one interaction.
  @Test func requestAndResponseShareTheExample() throws {
    let json: [String: PactValue] = ["Content-Type": "application/json"]
    let body: PactValue = ["id": .randomUUID(), "n": .randomInt(min: 3, max: 9)]
    let interaction = Interaction("x")
      .withRequest(method: .post, path: "/x", headers: json, body: body)
      .willRespondWith(status: 200, headers: json, body: body)
    let payload = try payloadOf(interaction)
    let request = try #require(payload.request.body)
    let response = try #require(payload.response.body)
    #expect(request.contents == response.contents)
    #expect(try TestJSON.parse(request.contents)["id"]?["value"]?.string == "00000000-0000-4000-8000-000000000000")
    #expect(try TestJSON.parse(request.contents)["n"]?["value"]?.number == 3)
  }
}
