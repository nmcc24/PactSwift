import Foundation
import PactSwift
import Testing

private enum Place: String, Sendable, CaseIterable, CustomTestStringConvertible {
  case requestBody, responseBody, requestHeader, responseHeader, query, path

  var testDescription: String { rawValue }

  /// The location the reason starts with.
  var location: String {
    switch self {
    case .requestBody: "request body"
    case .responseBody: "response body"
    case .requestHeader: "request header 'X-Regex'"
    case .responseHeader: "response header 'X-Regex'"
    case .query: "query parameter 'q'"
    case .path: "path"
    }
  }

  /// An interaction that carries `matcher` in this place.
  func interaction(_ matcher: PactValue) -> Interaction {
    let interaction = Interaction("a regex")
    switch self {
    case .requestBody:
      return interaction.withRequest(method: .post, path: "/r", body: ["v": matcher]).willRespondWith(status: 200)
    case .responseBody:
      return interaction.withRequest(method: .get, path: "/r").willRespondWith(status: 200, body: ["v": matcher])
    case .requestHeader:
      return interaction.withRequest(method: .get, path: "/r", headers: ["X-Regex": matcher])
        .willRespondWith(status: 200)
    case .responseHeader:
      return interaction.withRequest(method: .get, path: "/r")
        .willRespondWith(status: 200, headers: ["X-Regex": matcher])
    case .query:
      return interaction.withRequest(method: .get, path: "/r", query: ["q": [matcher]]).willRespondWith(status: 200)
    case .path:
      return interaction.withRequest(method: .get, path: matcher).willRespondWith(status: 200)
    }
  }
}

private enum Problem: String, Sendable, CaseIterable, CustomTestStringConvertible {
  case invalidPattern, noMatch

  var testDescription: String { rawValue }

  var pattern: String { self == .invalidPattern ? "/(" : #"/\d+"# }
  var example: String { self == .invalidPattern ? "/a" : "/a1" }
}

private struct Row: Sendable, CustomTestStringConvertible {
  let pattern: String
  let example: String
  var testDescription: String { "\(pattern) | \(example)" }
}

private let generatorPatterns: [String] = [#".+"#, #"[^\x01-\xFF]"#, #"[^[:^cntrl:]]"#, #"\x00"#]

private let acceptedRows: [Row] = [
  Row(pattern: #"[^/]+"#, example: #"a"#),
  Row(pattern: #"it's"#, example: #"it's"#),
  Row(pattern: #"\d{2}'\d{2}"#, example: #"12'34"#),
  Row(pattern: #"a\\"#, example: #"a\"#),
  Row(pattern: #"é+"#, example: #"éé"#),
  Row(pattern: #"a\\'b"#, example: #"a\'b"#),
  Row(pattern: #"'\\"#, example: #"'\"#),
  // Pins the pattern's quoting: with only quotes escaped, the core's string decoder turns a doubled backslash into one,
  // and Oniguruma then reads the pattern as a quote, which does not match the six-character example.
  Row(pattern: #"\\u0027"#, example: #"\u0027"#),
  // `\x5C` is a backslash to Oniguruma; the core's string decoder leaves `\x` alone.
  Row(pattern: #"\x5Cu0027"#, example: #"\u0027"#),
]

private func corePrefix(_ pattern: String) -> String {
  "response body: the Pact core could not generate an example for regex \(pattern) (it generates examples only for ASCII patterns without '.', "
    + #"\S, \W, \D or negated classes): "#
}

/// The reason of the `invalidInteraction` that `run` throws before the body runs.
private func rejectionBeforeTheBody(_ interaction: Interaction) async throws -> String? {
  try await withTemporaryDirectory { directory in
    let error = await thrownPactError {
      try await makePact(directory).run(interaction) { _ in Issue.record("the body ran") }
    }
    #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path))
    guard case .invalidInteraction(let failure)? = error else {
      Issue.record("expected invalidInteraction, got \(String(describing: error))")
      return nil
    }
    let description = failure.interactionDescription
    let reason = failure.reason
    #expect(description == "a regex")
    return reason
  }
}

@Suite("Regex matchers checked before a run", .timeLimit(.minutes(2)))
struct RegexMatcherRunTests {
  @Test(arguments: Place.allCases, Problem.allCases)
  fileprivate func aBadRegexIsRejectedAndNamesItsPlace(_ place: Place, _ problem: Problem) async throws {
    let matcher: PactValue = .regex(problem.pattern, example: problem.example)
    let reason = try await rejectionBeforeTheBody(place.interaction(matcher)) ?? ""
    switch problem {
    case .noMatch:
      #expect(
        reason
          == "\(place.location): regex(_:example:): the example '/a1' does not match the pattern '/\\d+'; the Pact core matches the whole value"
      )
    case .invalidPattern:
      #expect(
        reason.hasPrefix(
          "\(place.location): regex(_:example:): the pattern '/(' is not valid in the Pact core: '/(' is not a valid regular expression"
        ), "\(reason)")
    }
  }

  @Test func aRegexDeepInsideABodyIsChecked() async throws {
    let interaction = Interaction("a regex")
      .withRequest(method: .get, path: "/r")
      .willRespondWith(status: 200, body: ["items": .eachLike(["id": .regex(#"\d+"#, example: "x")])])
    let reason = try await rejectionBeforeTheBody(interaction)
    #expect(
      reason
        == #"response body: regex(_:example:): the example 'x' does not match the pattern '\d+'; the Pact core matches the whole value"#
    )
  }

  @Test func nulInARegexIsRejected() async throws {
    let interaction = Interaction("a regex")
      .withRequest(method: .get, path: "/r")
      .willRespondWith(status: 200, body: ["v": .regex("a\0", example: "a")])
    let reason = try await rejectionBeforeTheBody(interaction)
    #expect(reason == "response body: regex(_:example:): the pattern or the example contains a NUL character")
  }

  @Test(arguments: generatorPatterns)
  func aRefusedGeneratorPatternIsExplained(_ pattern: String) async throws {
    let interaction = Interaction("a regex")
      .withRequest(method: .get, path: "/r")
      .willRespondWith(status: 200, body: ["v": .randomString(regex: pattern, example: "a")])
    let reason = try await rejectionBeforeTheBody(interaction) ?? ""
    if pattern == #"\x00"# {
      #expect(
        reason
          == #"response body: randomString(regex:example:): the pattern '\x00' can produce a NUL character, which would abort the Pact core"#
      )
    } else {
      #expect(reason.hasPrefix(corePrefix(pattern)), "\(reason)")
      #expect(reason.contains("pattern can match invalid UTF-8"), "\(reason)")
    }
  }

  @Test(arguments: acceptedRows)
  fileprivate func aGoodRegexStillRuns(_ row: Row) async throws {
    let interaction = Interaction("a regex")
      .withRequest(method: .get, path: "/ok")
      .willRespondWith(status: 200, body: ["v": .regex(row.pattern, example: row.example)])
    try await withTemporaryDirectory { directory in
      try await makePact(directory).run(interaction) { server in
        let reply = try await call(server, "/ok")
        #expect(reply.status == 200)
      }
    }
  }

  /// The core splits the value of a list header such as `Accept` on commas and matches each trimmed element, so
  /// this ran, and the mock server accepted it, before the check existed.
  @Test func aRegexOnAListHeaderIsMatchedPerElement() async throws {
    let example = "application/json, text/plain"
    let interaction = Interaction("a regex")
      .withRequest(
        method: .get, path: "/ok", headers: ["Accept": .regex("[a-z]+/[a-z]+", example: example)]
      )
      .willRespondWith(status: 200)
    try await withTemporaryDirectory { directory in
      try await makePact(directory).run(interaction) { server in
        let reply = try await call(server, "/ok", headers: ["Accept": example])
        #expect(reply.status == 200)
      }
    }
  }

  /// The whole list is not what the core matches on a list header, so this example breaks its own pattern.
  @Test func aRegexThatNeedsTheWholeListIsRejectedOnAListHeader() async throws {
    let text = "application/json, text/plain"
    let interaction = Interaction("a regex")
      .withRequest(method: .get, path: "/ok", headers: ["Accept": .regex(text, example: text)])
      .willRespondWith(status: 200)
    let reason = try await rejectionBeforeTheBody(interaction)
    #expect(
      reason
        == "request header 'Accept': regex(_:example:): element 'application/json' of the comma-separated header value: "
        + "the example 'application/json' does not match the pattern '\(text)'; the Pact core matches the whole value"
    )
  }

  /// The core trims a header value before it matches, so a padded example is matched without its padding.
  @Test func aPaddedHeaderExampleIsTrimmedAsTheCoreTrims() async throws {
    let interaction = Interaction("a regex")
      .withRequest(method: .get, path: "/ok", headers: ["X-Regex": .regex("a", example: "  a ")])
      .willRespondWith(status: 200)
    try await withTemporaryDirectory { directory in
      try await makePact(directory).run(interaction) { server in
        let reply = try await call(server, "/ok", headers: ["X-Regex": "a"])
        #expect(reply.status == 200)
      }
    }
  }

  @Test func aPaddedHeaderPatternCannotMatchTheTrimmedExample() async throws {
    let interaction = Interaction("a regex")
      .withRequest(method: .get, path: "/ok", headers: ["X-Regex": .regex(" a", example: " a")])
      .willRespondWith(status: 200)
    let reason = try await rejectionBeforeTheBody(interaction)
    #expect(
      reason
        == "request header 'X-Regex': regex(_:example:): the example 'a' does not match the pattern ' a'; the Pact core matches the whole value"
    )
  }

  /// The generator writes the pattern as a matcher that Oniguruma reads, in another syntax than the generator's:
  /// `(?P<name>...)` is valid for the generator and not for the matcher.
  @Test func aGeneratorPatternOnlyTheGeneratorReadsIsRejected() async throws {
    let pattern = "(?P<y>[0-9]{4})"
    let interaction = Interaction("a regex")
      .withRequest(method: .get, path: "/r")
      .willRespondWith(status: 200, body: ["v": .randomString(regex: pattern, example: "2024")])
    let reason = try await rejectionBeforeTheBody(interaction) ?? ""
    #expect(
      reason.hasPrefix(
        "response body: randomString(regex:example:): the pattern '\(pattern)' is not valid in the Pact core: '\(pattern)' is not a valid regular expression"
      ), "\(reason)")
  }

  /// Under `equality` a pattern that Oniguruma cannot compile is accepted, because only the generator reads it.
  @Test func aGeneratorPatternWithAnExactExampleStillRuns() async throws {
    let interaction = Interaction("a regex")
      .withRequest(method: .get, path: "/ok")
      .willRespondWith(status: 200, body: ["v": .randomString(regex: "(?P<y>[0-9]{4})", example: "2024", verification: .exactExample)])
    try await withTemporaryDirectory { directory in
      try await makePact(directory).run(interaction) { server in
        let reply = try await call(server, "/ok")
        #expect(reply.status == 200)
      }
    }
  }

  /// Under `.exactExample` the example is still checked against the pattern, as written, before the server starts.
  @Test func anExactExampleThePatternDoesNotMatchIsRejected() async throws {
    let interaction = Interaction("a regex")
      .withRequest(method: .get, path: "/r")
      .willRespondWith(status: 200, body: ["v": .randomString(regex: "[0-9]{4}", example: "x", verification: .exactExample)])
    let reason = try await rejectionBeforeTheBody(interaction)
    #expect(
      reason
        == "response body: randomString(regex:example:): the example 'x' does not match the pattern '[0-9]{4}'; the Pact core matches the whole value"
    )
  }

  /// The response side of a list header: each element is checked, and the run goes ahead.
  @Test func aRegexOnAResponseListHeaderIsMatchedPerElement() async throws {
    let interaction = Interaction("a regex")
      .withRequest(method: .get, path: "/ok")
      .willRespondWith(status: 200, headers: ["Vary": .regex("[a-z]+", example: "accept, origin")])
    try await withTemporaryDirectory { directory in
      try await makePact(directory).run(interaction) { server in
        let reply = try await call(server, "/ok")
        #expect(reply.status == 200)
      }
    }
  }
}
