import Foundation
import PactSwift
import Testing

/// One value under the key `v` of a JSON object, and the bodies that must match it and not match it.
struct CoreRow: Sendable, CustomTestStringConvertible {
  let name: String
  let value: PactValue
  var matching: [String] = []
  var notMatching: [ExpectedMismatch] = []
  var checkGeneratedReply = true
  var testDescription: String { name }
}

/// The examples are fixed in both kinds. They differ in how a regex generator is refused: both know the one pattern
/// `\d{3}`, `.fixed` fails with `.unavailable` and `.system` with `.noCore`, so the rows also run when the example
/// source cannot ask the core.
enum SourceKind: Sendable, CaseIterable, CustomTestStringConvertible {
  case fixed, system

  var source: ExampleSource {
    switch self {
    case .fixed: return fixedSource()
    case .system: return ExampleSource(regexExample: { pattern in [#"\d{3}"#: "123"][pattern].map { .success($0) } ?? .failure(.noCore) })
    }
  }

  var testDescription: String { self == .fixed ? "fixed source" : "system source" }
}

private func mismatch(_ body: String, at path: String = "$.v") -> [ExpectedMismatch] {
  [ExpectedMismatch(body: body, path: path)]
}

let coreRows: [CoreRow] = matcherRows + generatorRows

private let matcherRows: [CoreRow] = [
  CoreRow(name: "like string", value: .like("a"), matching: [#"{"v":"zzz"}"#], notMatching: mismatch(#"{"v":1}"#)),
  CoreRow(
    name: "like object", value: .like(["a": 1, "b": "x"]), matching: [#"{"v":{"a":2,"b":"y"}}"#],
    notMatching: mismatch(#"{"v":{"a":"2","b":"y"}}"#, at: "$.v.a")),
  CoreRow(
    name: "like plain array", value: .like([1, 2]), matching: [#"{"v":[7,8]}"#],
    notMatching: mismatch(#"{"v":[1,"x"]}"#, at: "$.v[1]")),
  CoreRow(
    name: "plain array with per-index matchers", value: [.integerLike(1), .like("a")], matching: [#"{"v":[9,"b"]}"#],
    notMatching: mismatch(#"{"v":[9,2]}"#, at: "$.v[1]")),
  CoreRow(
    name: "eachLike object", value: .eachLike(["id": .integerLike(1)], max: 5),
    matching: [#"{"v":[{"id":4},{"id":5}]}"#], notMatching: mismatch(#"{"v":[{"id":"x"}]}"#, at: "$.v[0].id")),
  CoreRow(
    name: "like single-element array of a matcher", value: .like([.integerLike(1)]), matching: [#"{"v":[2,3,4]}"#],
    notMatching: mismatch(#"{"v":[2,"x"]}"#, at: "$.v[1]")),
  CoreRow(
    name: "eachKeyLikePlainValuesMatchByType", value: .eachKeyLike(["a": "x"]),
    matching: [#"{"v":{"other":"different"}}"#], notMatching: mismatch(#"{"v":{"other":1}}"#, at: "$.v.other")),
  CoreRow(name: "integerLike", value: .integerLike(1), notMatching: mismatch(#"{"v":1.5}"#)),
  CoreRow(name: "decimalLike", value: .decimalLike(12.5), matching: [#"{"v":99.25}"#], notMatching: mismatch(#"{"v":99}"#)),
  CoreRow(name: "decimalLike small double", value: .decimalLike(1e-300), notMatching: mismatch(#"{"v":99}"#)),
  CoreRow(name: "equalTo", value: .equalTo("a"), notMatching: mismatch(#"{"v":"b"}"#)),
  CoreRow(name: "matchNull", value: .matchNull(), notMatching: mismatch(#"{"v":1}"#)),
  CoreRow(
    name: "regex", value: .regex(#"\d{4}"#, example: "2020"), notMatching: mismatch(#"{"v":"20x0"}"#)),
  CoreRow(
    name: "includes and", value: .includes(["a", "b"]), matching: [#"{"v":"x a y b"}"#],
    notMatching: mismatch(#"{"v":"a only"}"#)),
  CoreRow(
    name: "includes or", value: .includes(["a", "b"], combine: .or), matching: [#"{"v":"only b"}"#],
    notMatching: mismatch(#"{"v":"neither"}"#)),
  CoreRow(name: "oneOf", value: .oneOf(["red", "green"]), notMatching: mismatch(#"{"v":"blue"}"#)),
  CoreRow(
    name: "eachKeyLike", value: .eachKeyLike(["a": ["n": .integerLike(1)]]), matching: [#"{"v":{"a":{"n":7}}}"#],
    notMatching: mismatch(#"{"v":{"a":{"n":"7"}}}"#, at: "$.v.a.n")),
]

private let generatorRows: [CoreRow] = [
  CoreRow(name: "randomInt", value: .randomInt(min: 10, max: 99), notMatching: mismatch(#"{"v":"10"}"#)),
  CoreRow(name: "randomDecimal", value: .randomDecimal(), notMatching: mismatch(#"{"v":99}"#)),
  CoreRow(name: "randomDecimal 1 digit", value: .randomDecimal(digits: 1)),
  CoreRow(name: "randomDecimal 2 digits", value: .randomDecimal(digits: 2)),
  CoreRow(name: "randomHexadecimal", value: .randomHexadecimal(), notMatching: mismatch(#"{"v":"xyz"}"#)),
  CoreRow(name: "randomString size", value: .randomString(size: 12)),
  CoreRow(
    name: "randomString regex", value: .randomString(regex: #"\d{3}"#, example: "456"), notMatching: mismatch(#"{"v":"12a"}"#)),
  CoreRow(
    name: "randomUUID simple", value: .randomUUID(format: .simple), notMatching: mismatch(#"{"v":"nope"}"#)),
  CoreRow(
    name: "randomUUID lowercase", value: .randomUUID(format: .lowercaseHyphenated),
    notMatching: mismatch(#"{"v":"nope"}"#)),
  CoreRow(
    name: "randomUUID uppercase", value: .randomUUID(format: .uppercaseHyphenated),
    notMatching: mismatch(#"{"v":"nope"}"#)),
  CoreRow(name: "randomUUID urn", value: .randomUUID(format: .urn), notMatching: mismatch(#"{"v":"nope"}"#)),
  // The core's boolean matcher also accepts the strings "true" and "false", so the probe is a number.
  CoreRow(name: "randomBool", value: .randomBool(), notMatching: mismatch(#"{"v":1}"#)),
  CoreRow(name: "randomDate", value: .randomDate()),
  CoreRow(
    name: "randomDate with a format", value: .randomDate(format: "dd-MM-yyyy"),
    notMatching: mismatch(#"{"v":"2020/01/01"}"#)),
  // Offsets of 12 hours or more, as an app under test sends them. The core's matcher reads them only with PactSwift's
  // patch, and these run at UTC on every PR, so an unpatched core goes red here whatever the runner's zone.
  CoreRow(
    name: "randomTime", value: .randomTime(),
    matching: [#"{"v":"19:08:09+13:00"}"#, #"{"v":"19:08:09+13:45"}"#, #"{"v":"19:08:09-12:00"}"#]),
  CoreRow(name: "randomTime with a format", value: .randomTime(format: "HH:mm")),
  CoreRow(
    name: "randomDateTime", value: .randomDateTime(),
    matching: [
      #"{"v":"2026-03-05T19:08:09+13:00"}"#, #"{"v":"2026-03-05T19:08:09+13:45"}"#,
      #"{"v":"2026-03-05T19:08:09-12:00"}"#,
    ]),
  CoreRow(
    name: "dateTime", value: .dateTime(format: "yyyy-MM-dd", example: Date(timeIntervalSince1970: 1_600_000_000))),
  CoreRow(name: "dateTimeExpression", value: .dateTimeExpression("today + 1 day", format: "yyyy-MM-dd")),
  CoreRow(name: "randomDate with a weekday and month", value: .randomDate(format: "EEE, d MMM yyyy")),
  // The core regenerates an exact example, so the generated reply is not checked. The probes lie outside the
  // range and differ from the UUID, so they never equal the example.
  CoreRow(
    name: "randomInt exactExample", value: .randomInt(min: 10, max: 99, verification: .exactExample),
    notMatching: mismatch(#"{"v":100}"#), checkGeneratedReply: false),
  CoreRow(
    name: "randomUUID exactExample", value: .randomUUID(verification: .exactExample),
    notMatching: mismatch(#"{"v":"00000000-0000-0000-0000-000000000000"}"#), checkGeneratedReply: false),
]

/// Sends every row through the real Pact core. The core generates in the process's zone, so the default
/// `randomTime()` and `randomDateTime()` rows and the `XXX`, `xxx` and `Z` rows of `acceptedFormatsRoundTrip` write an
/// offset of 12 hours or more on a machine at +12:00 or beyond (for example Pacific/Auckland in summer). PactSwift's
/// core (0.5.14 with the offset patch) reads such offsets; Pact core 0.5.13 does not, and those rows go red with it.
/// CI runs this suite at +14:00, -12:00 and +12:45 or +13:45 as well as at UTC. Never skip the rows.
@Suite("Core round trip", .serialized, .timeLimit(.minutes(2)))
struct CoreRoundTripTests {
  @Test(arguments: coreRows, SourceKind.allCases)
  func eachRowRoundTripsThroughTheCore(row: CoreRow, kind: SourceKind) async throws {
    try await coreRoundTrip(
      .object(["v": row.value]), matching: row.matching, notMatching: row.notMatching,
      checkGeneratedReply: row.checkGeneratedReply, examples: kind.source)
  }

  @Test func providerStateGeneratorSurvivesInBody() async throws {
    let body: PactValue = [
      "id": .fromProviderState("${id}", example: 1),
      "name": .fromProviderState("${name}", example: "Mary"),
    ]
    let result = try await coreRoundTrip(body, matching: [#"{"id":2,"name":"Bob"}"#])
    let generators = try #require(result.generators)
    #expect(generators["$.id"]?["type"]?.string == "ProviderState")
    #expect(generators["$.id"]?["expression"]?.string == "${id}")
    #expect(generators["$.name"]?["type"]?.string == "ProviderState")
    #expect(generators["$.name"]?["expression"]?.string == "${name}")
  }

  @Test func generatorRangesAreStoredExactly() async throws {
    let body: PactValue = [
      "n": .randomInt(min: .min, max: .max),
      "s": .randomString(size: 65_535),
    ]
    let result = try await coreRoundTrip(body, checkGeneratedReply: false)
    let generators = try #require(result.generators)
    #expect(generators["$.n"]?["min"]?.number == -2_147_483_648)
    #expect(generators["$.n"]?["max"]?.number == 2_147_483_647)
    #expect(generators["$.s"]?["size"]?.number == 65_535)
  }

  @Test(
    arguments: [
      "yyyy-MM-dd", "dd/MM/yyyy", "yyyy-MM-dd HH:mm:ss", "HH:mm", "HH:mm:ssXXX", "yyyy-MM-dd'T'HH:mm:ssXXX",
      "yyyy-MM-dd'T'HH:mm:ss.SSSxxx", "EEE, d MMM yyyy HH:mm:ss Z", "EEEE, MMMM d, yy h:mm a", "G yyyy",
    ], SourceKind.allCases)
  func acceptedFormatsRoundTrip(format: String, kind: SourceKind) async throws {
    try await coreRoundTrip(.object(["v": .randomDateTime(format: format)]), examples: kind.source)
  }

  @Test func eachLikeWritesEachRuleOnce() async throws {
    let result = try await coreRoundTrip(.object(["v": .eachLike(["id": .integerLike(1)], count: 3)]))
    let rules = try #require(result.rules)
    #expect(rules["$.v[*].id"]?["matchers"]?.items?.count == 1)
  }
}
