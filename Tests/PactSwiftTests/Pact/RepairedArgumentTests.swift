import Foundation
import PactSwift
import Testing

private struct Row: Sendable, CustomTestStringConvertible {
  let label: String
  let value: PactValue
  /// What the reason shows after "got".
  var expected: String = ""
  var testDescription: String { label }
}

private let nonStringPaths: [Row] = [
  Row(label: "int", value: .int(1), expected: "int(1)"),
  Row(label: "double", value: .double(1.5), expected: "double(1.5)"),
  Row(label: "bool", value: .bool(true), expected: "bool(true)"),
  Row(label: "decimal", value: .decimal(Decimal(string: "2.5") ?? 0), expected: "decimal(2.5)"),
]

private let slashlessPathMatchers: [Row] = [
  Row(label: "regex", value: .regex(#"\w+"#, example: "users"), expected: "users"),
  Row(label: "like", value: .like("users"), expected: "users"),
  Row(label: "like of a number", value: .like(1), expected: "1"),
  Row(label: "empty example", value: .regex(".*", example: "")),
  Row(label: "provider state", value: .fromProviderState("/users/${id}", example: "users/1"), expected: "users/1"),
]

private let slashedPathMatchers: [Row] = [
  Row(label: "regex", value: .regex(#"/users/\d+"#, example: "/users/1")),
  Row(label: "provider state", value: .fromProviderState("/users/${id}", example: "/users/1")),
  Row(label: "provider state parameter name", value: .fromProviderState("userPath", example: "/users/1")),
  Row(label: "provider state variable first", value: .fromProviderState("${base}/users", example: "/users")),
]

private let slashlessExpressions: [Row] = [
  Row(label: "plain", value: .fromProviderState("users/${id}", example: "/users/1"), expected: "users/${id}"),
  Row(
    label: "template", value: .fromProviderState("api/${version}/users", example: "/api/1/users"),
    expected: "api/${version}/users"),
]

/// A generator function at the path, and the constructor that the reason names.
private struct GeneratorPathCase: Sendable, CustomTestStringConvertible {
  let label: String
  let value: PactValue
  let constructor: String
  var testDescription: String { label }
}

private let generatorsAtThePath: [GeneratorPathCase] = [
  GeneratorPathCase(label: "randomInt", value: .randomInt(), constructor: "randomInt(min:max:)"),
  GeneratorPathCase(label: "randomDecimal", value: .randomDecimal(), constructor: "randomDecimal(digits:)"),
  GeneratorPathCase(label: "randomHexadecimal", value: .randomHexadecimal(), constructor: "randomHexadecimal(digits:)"),
  GeneratorPathCase(label: "randomString(size:)", value: .randomString(), constructor: "randomString(size:)"),
  // The examples of these two start with a slash, so the old check on the example accepted them.
  GeneratorPathCase(
    label: "randomString(regex:example:)", value: .randomString(regex: "/users/[0-9]+", example: "/users/1"),
    constructor: "randomString(regex:example:)"),
  GeneratorPathCase(label: "randomUUID", value: .randomUUID(), constructor: "randomUUID(format:)"),
  GeneratorPathCase(label: "randomBool", value: .randomBool(), constructor: "randomBool()"),
  GeneratorPathCase(label: "randomDate", value: .randomDate(format: "'/'yyyy"), constructor: "randomDate(format:)"),
  GeneratorPathCase(label: "randomTime", value: .randomTime(), constructor: "randomTime(format:)"),
  GeneratorPathCase(label: "randomDateTime", value: .randomDateTime(), constructor: "randomDateTime(format:)"),
  GeneratorPathCase(
    label: "dateTime", value: .dateTime(format: "'/'yyyy", example: Date(timeIntervalSince1970: 0)),
    constructor: "dateTime(format:example:)"),
  GeneratorPathCase(
    label: "dateTimeExpression", value: .dateTimeExpression("today", format: "'/'yyyy"),
    constructor: "dateTimeExpression(_:format:)"),
  GeneratorPathCase(label: "in like", value: .like(.randomUUID()), constructor: "randomUUID(format:)"),
  GeneratorPathCase(label: "in equalTo", value: .equalTo(.randomInt()), constructor: "randomInt(min:max:)"),
  GeneratorPathCase(label: "in eachLike", value: .eachLike(.randomUUID()), constructor: "randomUUID(format:)"),
  GeneratorPathCase(label: "in oneOf", value: .oneOf([.randomInt()]), constructor: "randomInt(min:max:)"),
  GeneratorPathCase(label: "in eachKeyLike", value: .eachKeyLike(["k": .randomBool()]), constructor: "randomBool()"),
  GeneratorPathCase(label: "in an array", value: [.randomDecimal()], constructor: "randomDecimal(digits:)"),
  // The members are walked in key order, so "a" is found before "b".
  GeneratorPathCase(
    label: "in an object, in key order", value: ["b": .randomBool(), "a": .randomInt()],
    constructor: "randomInt(min:max:)"),
  GeneratorPathCase(
    label: "in the example of fromProviderState",
    value: .fromProviderState("/u/${id}", example: .randomString(regex: "/u/[0-9]+", example: "/u/1")),
    constructor: "randomString(regex:example:)"),
]

private struct ContentTypeCase: Sendable, CustomTestStringConvertible {
  let label: String
  let part: String
  let example: String
  let interaction: Interaction
  var testDescription: String { label }
}

private func requestWith(_ header: String, _ value: PactValue) -> Interaction {
  ping().withRequest(method: .post, path: "/x", headers: [header: value], body: "hello")
}

private func responseWith(_ header: String, _ value: PactValue) -> Interaction {
  ping().willRespondWith(status: 200, headers: [header: value], body: "hello")
}

private let nonJSONContentTypeMatchers: [ContentTypeCase] = [
  ContentTypeCase(
    label: "request regex", part: "request", example: "text/plain",
    interaction: requestWith("Content-Type", .regex("text/.*", example: "text/plain"))),
  ContentTypeCase(
    label: "response regex", part: "response", example: "text/plain",
    interaction: responseWith("Content-Type", .regex("text/.*", example: "text/plain"))),
  ContentTypeCase(
    label: "request like", part: "request", example: "text/plain",
    interaction: requestWith("Content-Type", .like("text/plain"))),
  ContentTypeCase(
    label: "lower-case name", part: "request", example: "text/plain",
    interaction: requestWith("content-type", .regex("text/.*", example: "text/plain"))),
  ContentTypeCase(
    label: "includes without generate", part: "response", example: "json",
    interaction: responseWith("Content-Type", .includes(["json"]))),
  ContentTypeCase(
    label: "oneOf", part: "request", example: "text/plain",
    interaction: requestWith("Content-Type", .oneOf(["text/plain", "application/json"]))),
]

private let jsonContentTypeMatchers: [ContentTypeCase] = [
  ContentTypeCase(
    label: "regex", part: "request", example: "application/json",
    interaction: requestWith("Content-Type", .regex("application/.*", example: "application/json"))),
  ContentTypeCase(
    label: "includes with generate", part: "response", example: "application/json",
    interaction: responseWith("Content-Type", .includes(["json"], generate: "application/json"))),
]

private let nonStringContentTypes: [Row] = [
  Row(label: "int", value: .int(1), expected: "int(1)"),
  Row(label: "bool", value: .bool(true), expected: "bool(true)"),
  Row(label: "double", value: .double(1.5), expected: "double(1.5)"),
]

@Suite("Arguments 2.0 no longer repairs", .timeLimit(.minutes(2)))
struct RepairedArgumentTests {
  private static let reversedBounds =
    "response body: eachLike(_:min:max:count:): min 5 is greater than max 3"

  @Test func reversedEachLikeBoundsAreRejected() {
    let interaction = ping().willRespondWith(status: 200, body: ["tags": .eachLike("tag", min: 5, max: 3)])
    #expect(rejection(of: interaction) == Self.reversedBounds)
  }

  @Test func reversedBoundsThrowBeforeTheBodyRuns() async throws {
    let interaction = Interaction("tags")
      .withRequest(method: .get, path: "/tags")
      .willRespondWith(status: 200, body: ["tags": .eachLike("tag", min: 5, max: 3)])
    try await withTemporaryDirectory { directory in
      let error = await thrownPactError {
        try await makePact(directory).run(interaction) { _ in
          Issue.record("the body ran")
        }
      }
      guard case .invalidInteraction(let failure)? = error else {
        Issue.record("unexpected result \(String(describing: error))")
        return
      }
      let description = failure.interactionDescription
      let reason = failure.reason
      #expect(description == "tags")
      #expect(reason == Self.reversedBounds)
      #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path))
    }
  }

  @Test(arguments: [10, 12, 100])
  func randomDecimalDigitsAboveNineAreRejected(digits: Int) {
    let interaction = ping().willRespondWith(status: 200, body: ["n": .randomDecimal(digits: digits)])
    #expect(rejection(of: interaction) == "response body: randomDecimal(digits:): digits \(digits) is above 9")
  }

  @Test func nineDigitsAreStillAccepted() {
    let interaction = ping().willRespondWith(status: 200, body: ["n": .randomDecimal(digits: 9)])
    #expect(rejection(of: interaction) == nil)
  }

  @Test(arguments: nonStringPaths)
  fileprivate func aPlainPathMustBeAString(_ row: Row) {
    let interaction = ping().withRequest(method: .get, path: row.value)
    #expect(rejection(of: interaction) == "path: a plain path must be a string that starts with '/', got \(row.expected)")
  }

  @Test(arguments: slashlessPathMatchers)
  fileprivate func aPathMatcherExampleMustStartWithASlash(_ row: Row) {
    let interaction = ping().withRequest(method: .get, path: row.value)
    #expect(
      rejection(of: interaction)
        == "path: the example of a matcher at the path must start with '/', got '\(row.expected)'"
    )
  }

  @Test(arguments: slashedPathMatchers)
  fileprivate func pathMatchersWithASlashAreAccepted(_ row: Row) {
    let interaction = ping().withRequest(method: .get, path: row.value)
    #expect(rejection(of: interaction) == nil)
  }

  @Test(arguments: slashlessExpressions)
  fileprivate func aProviderStateExpressionAtThePathMustStartWithASlash(_ row: Row) {
    let interaction = ping().withRequest(method: .get, path: row.value)
    #expect(
      rejection(of: interaction)
        == "path: a fromProviderState expression at the path that holds '${' must start with '/' or '${', got '\(row.expected)'"
    )
  }

  @Test(arguments: generatorsAtThePath)
  fileprivate func aGeneratorAtThePathIsRejected(_ row: GeneratorPathCase) {
    let interaction = ping().withRequest(method: .get, path: row.value)
    #expect(
      rejection(of: interaction)
        == "path: \(row.constructor) is a generator, and a generator cannot be at the path: the mock server matches the path by equality on its example, and the provider is sent a newly generated path; use regex(_:example:) for a path the client builds, or fromProviderState(_:example:) when the provider supplies it"
    )
  }

  /// `rejection(of:)` uses a source with a fake Pact core that refuses `.+`. So this shows that the path check runs
  /// before the pattern is probed, not that the real core is avoided.
  @Test func aRegexGeneratorAtThePathIsRejectedBeforeEncoding() {
    let interaction = ping().withRequest(method: .get, path: .randomString(regex: ".+", example: "/x"))
    #expect(
      rejection(of: interaction)
        == "path: randomString(regex:example:) is a generator, and a generator cannot be at the path: the mock server matches the path by equality on its example, and the provider is sent a newly generated path; use regex(_:example:) for a path the client builds, or fromProviderState(_:example:) when the provider supplies it"
    )
  }

  @Test func generatorsInQueryAndHeadersAreAccepted() {
    let queries: [PactValue] = [.randomUUID(), .randomInt(verification: .exactExample)]
    for value in queries {
      #expect(rejection(of: ping().withRequest(method: .get, path: "/x", query: ["q": [value]])) == nil)
      #expect(rejection(of: ping().withRequest(method: .get, path: "/x", headers: ["X-Q": value])) == nil)
    }
  }

  /// A raw combining mark is never a valid path byte, so the path is still rejected. The message shows that the slash
  /// check passed: the rejection is the one for an unencoded path, not the one for a missing '/'.
  @Test(arguments: [PactValue.string("/\u{0301}x"), .regex(".*", example: "/\u{0301}x")])
  func aSlashFollowedByACombiningMarkIsStillASlash(_ path: PactValue) {
    #expect(
      rejection(of: ping().withRequest(method: .get, path: path))
        == "path: a plain path is matched exactly as a client sends it, percent-encoded; write '/%CC%81x' instead of '/\u{0301}x'"
    )
  }

  @Test(arguments: nonJSONContentTypeMatchers)
  fileprivate func aContentTypeMatcherWithANonJSONExampleIsRejected(_ row: ContentTypeCase) {
    #expect(
      rejection(of: row.interaction)
        == "\(row.part) header 'Content-Type': the example '\(row.example)' of the matcher or generator is not a JSON type, but a body is sent as JSON unless Content-Type is a plain value; give it a JSON example (for includes, pass generate:), or give Content-Type as a plain value to send a non-JSON body"
    )
  }

  @Test(arguments: jsonContentTypeMatchers)
  fileprivate func aContentTypeMatcherWithAJSONExampleIsAccepted(_ row: ContentTypeCase) {
    #expect(rejection(of: row.interaction) == nil)
  }

  @Test func aGeneratorAtContentTypeWithABodyIsRejected() {
    let interaction = responseWith("Content-Type", .randomString())
    #expect(
      rejection(of: interaction)?.hasPrefix("response header 'Content-Type': the example '") == true
    )
  }

  @Test(arguments: nonStringContentTypes)
  fileprivate func aPlainContentTypeThatIsNotAStringIsRejectedWithABody(_ row: Row) {
    #expect(
      rejection(of: requestWith("Content-Type", row.value))
        == "request header 'Content-Type': a plain Content-Type must be a string, got \(row.expected)"
    )
  }

  @Test func aPlainContentTypeThatIsNotAStringIsAcceptedWithoutABody() {
    let interaction = ping().withRequest(method: .get, path: "/x", headers: ["Content-Type": 1])
    #expect(rejection(of: interaction) == nil)
  }

  @Test func aBadHeaderIsReportedBeforeABadBody() {
    let interaction = ping().willRespondWith(
      status: 200,
      headers: ["X": .null],
      body: ["tags": .eachLike("tag", min: 5, max: 3)]
    )
    #expect(rejection(of: interaction)?.hasPrefix("response header 'X'") == true)
  }

  @Test func aContentTypeMatcherWithoutABodyIsAccepted() {
    let interaction = ping().withRequest(
      method: .get,
      path: "/x",
      headers: ["Content-Type": .regex("text/.*", example: "text/plain")]
    )
    #expect(rejection(of: interaction) == nil)
  }

  @Test func eachLikeWithMaxAloneAcceptsAnEmptyArray() async throws {
    let interaction = Interaction("tags")
      .withRequest(
        method: .post,
        path: "/tags",
        headers: ["Content-Type": "application/json"],
        body: ["tags": .eachLike("tag", max: 3)]
      )
      .willRespondWith(status: 200)
    try await withTemporaryDirectory { directory in
      let reply = try await makePact(directory).run(interaction) { server in
        try await call(
          server,
          "/tags",
          method: "POST",
          headers: ["Content-Type": "application/json"],
          body: #"{"tags":[]}"#
        )
      }
      #expect(reply.status == 200)
    }
  }
}
