import Foundation
import PactSwift

// One case per 1.x example generator, and per UUID format. Every generator pins its example with
// `.exactExample`: the pact then verifies the provider's value by equality, as 1.x did where it wrote no rule.
extension Golden {
  static let generatorCases: [Case] = makeGeneratorCases()

  private static func makeGeneratorCases() -> [Case] {
    let exact = PactValue.GeneratorVerification.exactExample
    var cases: [Case] = []

    // These four appear in a body only.
    cases.append(bodyCase("randomInt", .randomInt(min: 10, max: 99, verification: exact), bad: "100"))
    cases.append(bodyCase("randomIntDefault", .randomInt(verification: exact), bad: "-1"))
    cases.append(bodyCase("randomDecimal", .randomDecimal(digits: 6, verification: exact), bad: "0.5"))
    cases.append(bodyCase("randomBool", .randomBool(verification: exact), bad: quoted("yes")))

    // The other 15 are strings, so they appear in a body, a header and a query. `bad` looks valid, but is never
    // what the generator produces.
    func text(_ slug: String, _ value: PactValue, bad: String) -> [Case] {
      stringCases(slug, value, bodyBad: quoted(bad), textBad: bad)
    }
    cases += text("randomHexadecimal", .randomHexadecimal(digits: 8, verification: exact), bad: "abcdef12")
    cases += text("randomStringSize", .randomString(size: 12, verification: exact), bad: "------------")
    cases += text("randomStringRegex", .randomString(regex: #"\d{3}-[a-z]{2}"#, example: "123-ab", verification: exact), bad: "12-ab")
    cases += text("randomUuidSimple", .randomUUID(format: .simple, verification: exact), bad: "00000000000000000000000000000000")
    cases += text(
      "randomUuidLower", .randomUUID(format: .lowercaseHyphenated, verification: exact),
      bad: "00000000-0000-0000-0000-000000000000")
    cases += text(
      "randomUuidUpper", .randomUUID(format: .uppercaseHyphenated, verification: exact),
      bad: "00000000-0000-0000-0000-000000000000")
    cases += text(
      "randomUuidUrn", .randomUUID(format: .urn, verification: exact),
      bad: "urn:uuid:00000000-0000-0000-0000-000000000000")
    cases += text("randomDate", .randomDate(verification: exact), bad: "1999-01-01")
    cases += text("randomDateFormat", .randomDate(format: "dd/MM/yyyy", verification: exact), bad: "01/01/1999")
    cases += text("randomTime", .randomTime(verification: exact), bad: "99:99:99Z")
    cases += text("randomTimeFormat", .randomTime(format: "HH:mm", verification: exact), bad: "99:99")
    cases += text("randomDateTime", .randomDateTime(verification: exact), bad: "1999-01-01T00:00:00Z")
    cases += text(
      "randomDateTimeFormat", .randomDateTime(format: "yyyy-MM-dd HH:mm:ss", verification: exact),
      bad: "1999-01-01 00:00:00")
    cases += text(
      "dateTime", .dateTime(format: "yyyy-MM-dd", example: fixedDate, verification: exact), bad: "2020-09-14")
    cases += text(
      "dateTimeExpression",
      .dateTimeExpression("today + 1 day", format: "yyyy-MM-dd", verification: exact), bad: "1999-01-01")
    return cases
  }
}
