import PactFFI
import PactSwift
import Testing

/// A valid interaction, for tests that change one thing.
func ping(_ description: String = "a ping") -> Interaction {
  Interaction(description)
    .withRequest(method: .get, path: "/ping")
    .willRespondWith(status: 200)
}

func payloadOf(_ interaction: Interaction) throws(PactError) -> InteractionPayload {
  try interaction.payload(examples: fixedSource())
}

/// The reason of the `invalidInteraction` error, or nil when the interaction is valid.
func rejection(of interaction: Interaction) -> String? {
  do throws(PactError) {
    _ = try payloadOf(interaction)
    return nil
  } catch {
    if case .invalidInteraction(let failure) = error { return failure.reason }
    return "unexpected error: \(error)"
  }
}

struct ReservedKeyCase: Sendable, CustomTestStringConvertible {
  var name: String
  var interaction: Interaction
  var testDescription: String { name }
}

private let reservedKeyCases: [ReservedKeyCase] = [
  ReservedKeyCase(
    name: "top-level body",
    interaction: Interaction("x")
      .withRequest(method: .post, path: "/x", body: ["pact:matcher:type": "regex"])
      .willRespondWith(status: 200)
  ),
  ReservedKeyCase(
    name: "nested object",
    interaction: Interaction("x")
      .withRequest(method: .get, path: "/x")
      .willRespondWith(status: 200, body: ["a": ["b": ["pact:generator:type": "Uuid"]]])
  ),
  ReservedKeyCase(
    name: "inside like",
    interaction: Interaction("x")
      .withRequest(method: .post, path: "/x", body: .like(["pact:x": 1]))
      .willRespondWith(status: 200)
  ),
  ReservedKeyCase(
    name: "inside eachLike",
    interaction: Interaction("x")
      .withRequest(method: .get, path: "/x")
      .willRespondWith(status: 200, body: .eachLike(["items": ["pact:x": 1]]))
  ),
  ReservedKeyCase(
    name: "provider state params",
    interaction: ping("x").given("a state", ["nested": ["pact:x": 1]])
  ),
]

@Test(.timeLimit(.minutes(2))) func initsWithDescription() {
  #expect(Interaction("a request").description == "a request")
}

@Test(.timeLimit(.minutes(2))) func givenWithArray() throws {
  let interaction = ping().given([Interaction.ProviderState("one"), Interaction.ProviderState("two", params: ["id": 1])])
  let states = try payloadOf(interaction).providerStates
  #expect(states.map(\.name) == ["one", "two"])
  #expect(states.map(\.paramsJSON) == [nil, #"{"id":1}"#])
}

@Test(.timeLimit(.minutes(2))) func givenVariadic() throws {
  let interaction = ping().given(Interaction.ProviderState("one"), Interaction.ProviderState("two")).given("three")
  #expect(try payloadOf(interaction).providerStates.map(\.name) == ["one", "two", "three"])
}

@Test(.timeLimit(.minutes(2))) func givenWithParamsEncodesJSON() throws {
  let interaction = ping().given("a user exists", ["name": "Mary", "id": 42])
  #expect(try payloadOf(interaction).providerStates.first?.paramsJSON == #"{"id":42,"name":"Mary"}"#)
}

@Test(.timeLimit(.minutes(2)), arguments: [
  ["id": PactValue.integerLike(1)],
  ["ids": PactValue.array([.randomUUID()])],
])
func givenWithMatcherParamsIsRejected(params: [String: PactValue]) {
  let reason = rejection(of: ping().given("a state", params))
  #expect(reason?.contains("provider state 'a state': provider state parameters must be plain values") == true)
}

@Test(.timeLimit(.minutes(2))) func headersAndQuerySortedByName() throws {
  let interaction = Interaction("sorted")
    .withRequest(
      method: .get,
      path: "/x",
      query: ["b": ["1"], "a": ["2"], "B": ["3"]],
      headers: ["Zeta": "1", "alpha": "2", "Beta": "3"]
    )
    .willRespondWith(status: 200, headers: ["y": "1", "X": "2"])
  let payload = try payloadOf(interaction)
  // Unicode scalar order: upper case before lower case.
  #expect(payload.request.query.map(\.name) == ["B", "a", "b"])
  #expect(payload.request.headers.map(\.name) == ["Beta", "Zeta", "alpha"])
  #expect(payload.response.headers.map(\.name) == ["X", "y"])
}

@Test(.timeLimit(.minutes(2))) func queryValuesKeepOrder() throws {
  let interaction = ping().withRequest(method: .get, path: "/x", query: ["tag": ["b", "a", "c"]])
  #expect(try payloadOf(interaction).request.query.first?.values == [#"{"value":"b"}"#, #"{"value":"a"}"#, #"{"value":"c"}"#])
}

@Test(.timeLimit(.minutes(2))) func queryNullIsNoValue() throws {
  let interaction = ping().withRequest(method: .get, path: "/x", query: ["flag": [.null]])
  #expect(try payloadOf(interaction).request.query.first?.values == [nil])
}

@Test(.timeLimit(.minutes(2))) func emptyQueryValuesRejected() {
  let reason = rejection(of: ping().withRequest(method: .get, path: "/x", query: ["q": []]))
  #expect(reason == "query parameter 'q': use [.null] for a parameter without a value")
}

@Test(.timeLimit(.minutes(2))) func queryMatcherWithSeveralValuesRejected() {
  let interaction = ping().withRequest(method: .get, path: "/x", query: ["q": [.integerLike(1), "2"]])
  #expect(
    rejection(of: interaction)
      == "query parameter 'q': only one value of a query parameter can carry a matcher or generator"
  )
}

@Test(.timeLimit(.minutes(2))) func headerNamesDifferingInCaseRejected() {
  let interaction = ping().withRequest(method: .get, path: "/x", headers: ["Accept": "a", "accept": "b"])
  #expect(rejection(of: interaction)?.contains("the name appears twice, ignoring case") == true)
}

@Test(.timeLimit(.minutes(2))) func nullHeaderRejected() {
  let interaction = ping().withRequest(method: .get, path: "/x", headers: ["X-Token": .null])
  #expect(rejection(of: interaction)?.hasPrefix("request header 'X-Token': ") == true)
}

@Test(.timeLimit(.minutes(2))) func arrayPathRejected() {
  let interaction = ping().withRequest(method: .get, path: ["a"])
  #expect(rejection(of: interaction)?.hasPrefix("path: ") == true)
}

@Test(.timeLimit(.minutes(2)), arguments: [-1, 0, 99, 600, 1000])
func statusOutOfRangeRejected(status: Int) {
  #expect(rejection(of: ping().willRespondWith(status: status)) == "response status \(status) is outside 100...599")
}

@Test(.timeLimit(.minutes(2))) func missingRequestOrResponseRejected() {
  let noRequest = Interaction("x").willRespondWith(status: 200)
  let noResponse = Interaction("x").withRequest(method: .get, path: "/x")
  #expect(rejection(of: noRequest) == "has no request")
  #expect(rejection(of: noResponse) == "has no response")
}

@Test(.timeLimit(.minutes(2))) func emptyDescriptionRejected() {
  #expect(rejection(of: ping("")) == "the description is empty")
}

@Test(.timeLimit(.minutes(2)), arguments: ["", "users"])
func plainPathMustStartWithSlash(path: String) {
  let reason = rejection(of: ping().withRequest(method: .get, path: .string(path)))
  #expect(reason == "path: a plain path must start with '/', got '\(path)'")
}

private let queryOrFragmentReason =
  "; give query parameters as query:, and leave out the fragment, which a client never sends"

@Test(.timeLimit(.minutes(2)), arguments: ["/users?page=1", "/a#f", "/?", "/a?"])
func plainPathWithQueryOrFragmentRejected(path: String) {
  let reason = rejection(of: ping().withRequest(method: .get, path: .string(path)))
  #expect(reason == "path: a plain path cannot contain '?' or '#', got '\(path)'" + queryOrFragmentReason)
}

@Test(.timeLimit(.minutes(2))) func matcherExampleAtPathWithQueryOrFragmentRejected() {
  let matchers: [PactValue] = [
    .like("/a?x"),
    .equalTo("/a?x"),
    .regex(#"/a.+"#, example: "/a?x"),
    .like("/a#x"),
  ]
  for matcher in matchers {
    let reason = rejection(of: ping().withRequest(method: .get, path: matcher))
    #expect(reason?.hasPrefix("path: a plain path cannot contain '?' or '#', got '/a") == true, "\(matcher)")
  }
}

@Test(.timeLimit(.minutes(2))) func providerStateExpressionAtPathWithQueryRejected() {
  let query = rejection(
    of: ping().withRequest(method: .get, path: .fromProviderState("/users/${id}?x=1", example: "/users/1"))
  )
  #expect(query == "path: a plain path cannot contain '?' or '#', got '/users/${id}?x=1'" + queryOrFragmentReason)
  let fragment = rejection(
    of: ping().withRequest(method: .get, path: .fromProviderState("/users/${id}#top", example: "/users/1"))
  )
  #expect(fragment == "path: a plain path cannot contain '?' or '#', got '/users/${id}#top'" + queryOrFragmentReason)
}

@Test(.timeLimit(.minutes(2)), arguments: ["/a%20b", "/caf%C3%A9", "/a%3Fb", "/a%23b"])
func percentEncodedCharactersAccepted(path: String) {
  #expect(rejection(of: ping().withRequest(method: .get, path: .string(path))) == nil)
}

@Test(
  .timeLimit(.minutes(2)),
  arguments: [("/a b", "/a%20b"), ("/caf\u{E9}", "/caf%C3%A9"), ("/a\nb", "/a%0Ab"), ("/a\u{7F}", "/a%7F")])
func unencodedPathCharactersRejected(path: String, encoded: String) {
  let expected = "path: a plain path is matched exactly as a client sends it, percent-encoded; write '\(encoded)' instead of '\(path)'"
  #expect(rejection(of: ping().withRequest(method: .get, path: .string(path))) == expected)
  #expect(rejection(of: ping().withRequest(method: .get, path: .like(.string(path)))) == expected)
}

@Test(.timeLimit(.minutes(2))) func emptyHeaderOrQueryNameRejected() {
  let header = ping().withRequest(method: .get, path: "/x", headers: ["": "1"])
  let query = ping().withRequest(method: .get, path: "/x", query: ["": ["1"]])
  let responseHeader = ping().willRespondWith(status: 200, headers: ["": "1"])
  #expect(rejection(of: header) == "a request header name is empty")
  #expect(rejection(of: query) == "a query parameter name is empty")
  #expect(rejection(of: responseHeader) == "a response header name is empty")
}

@Test(.timeLimit(.minutes(2))) func nulInHeaderValueNamesTheHeader() {
  let interaction = ping().withRequest(method: .get, path: "/x", headers: ["X-Token": "a\0b"])
  #expect(rejection(of: interaction) == "request header 'X-Token' contains a NUL character")
}

enum HeaderPart: String, Sendable, CaseIterable, CustomTestStringConvertible {
  case request, response

  var testDescription: String { rawValue }

  func interaction(headers: [String: PactValue]) -> Interaction {
    switch self {
    case .request: ping().withRequest(method: .get, path: "/x", headers: headers)
    case .response: ping().willRespondWith(status: 200, headers: headers)
    }
  }
}

private let controlCharacterSuffix = "; a header value cannot hold control characters other than tab"

@Test(
  .timeLimit(.minutes(2)),
  arguments: HeaderPart.allCases,
  ["X T", "X:Y", "X-é", "X\r\nY", "(x)", "a/b", "X\u{7F}", "X\u{1}"]
)
func headerNameMustBeAToken(part: HeaderPart, name: String) {
  let reason = rejection(of: part.interaction(headers: [name: "v"]))
  #expect(reason?.hasPrefix("\(part.rawValue) header '\(name)': a header name may hold only letters, digits and ") == true)
  #expect(reason?.contains(" (an RFC 9110 token), found U+") == true)
}

@Test(.timeLimit(.minutes(2))) func headerNameReportsTheFirstOffendingCharacter() {
  let reason = rejection(of: ping().withRequest(method: .get, path: "/x", headers: ["X T": "v"]))
  #expect(
    reason
      == "request header 'X T': a header name may hold only letters, digits and !#$%&'*+-.^_`|~ (an RFC 9110 token), found U+0020"
  )
}

@Test(.timeLimit(.minutes(2)), arguments: HeaderPart.allCases)
func tokenHeaderNamesAccepted(part: HeaderPart) {
  let names = ["X-Token", "x_y", "A1", "!#$%&'*+-.^_`|~", "Content-Type"]
  for name in names {
    let value: PactValue = name == "Content-Type" ? "text/plain" : "v"
    #expect(rejection(of: part.interaction(headers: [name: value])) == nil, "\(name)")
  }
}

@Test(.timeLimit(.minutes(2)), arguments: HeaderPart.allCases)
func controlCharacterInPlainHeaderValueRejected(part: HeaderPart) {
  let reason = rejection(of: part.interaction(headers: ["X-Bad": "a\r\nb"]))
  #expect(reason == "\(part.rawValue) header 'X-Bad' contains the control character U+000D" + controlCharacterSuffix)
  let delete = rejection(of: part.interaction(headers: ["X-Bad": "a\u{7F}b"]))
  #expect(delete == "\(part.rawValue) header 'X-Bad' contains the control character U+007F" + controlCharacterSuffix)
}

@Test(.timeLimit(.minutes(2)), arguments: HeaderPart.allCases)
func tabInHeaderValueAccepted(part: HeaderPart) {
  #expect(rejection(of: part.interaction(headers: ["X-Tab": "a\tb"])) == nil)
}

@Test(.timeLimit(.minutes(2)), arguments: HeaderPart.allCases)
func controlCharacterInHeaderMatcherExampleRejected(part: HeaderPart) {
  let matchers: [PactValue] = [.like("a\nb"), .regex(#"a.b"#, example: "a\nb")]
  for matcher in matchers {
    let reason = rejection(of: part.interaction(headers: ["X-Bad": matcher]))
    #expect(
      reason
        == "\(part.rawValue) header 'X-Bad': the example of its matcher or generator contains the control character U+000A"
        + controlCharacterSuffix,
      "\(matcher)"
    )
  }
}

@Test(.timeLimit(.minutes(2))) func nulInOtherPlacesNamesThePlace() {
  #expect(rejection(of: ping("a\0b")) == "description contains a NUL character")
  #expect(rejection(of: ping().given("a\0b")) == "provider state name contains a NUL character")
  #expect(
    rejection(of: ping().withRequest(method: .get, path: "/x", query: ["q": ["a\0b"]]))
      == "query parameter 'q' contains a NUL character"
  )
  #expect(
    rejection(of: ping().willRespondWith(status: 200, headers: ["Content-Type": "text/plain"], body: .string("a\0b")))
      == "response body contains a NUL character"
  )
}

@Test(.timeLimit(.minutes(2)), arguments: reservedKeyCases)
func pactKeyRejectedInBodyAndParams(testCase: ReservedKeyCase) {
  let reason = rejection(of: testCase.interaction)
  #expect(reason?.contains("is reserved by the Pact core") == true, "reason: \(reason ?? "none")")
}

@Test(.timeLimit(.minutes(2))) func methodRawValuesAreUpperCase() throws {
  for method in Interaction.Method.allCases {
    #expect(method.rawValue == method.rawValue.uppercased())
  }
  #expect(Interaction.Method.allCases.count == 9)
  let payload = try payloadOf(ping().withRequest(method: .patch, path: "/x"))
  #expect(payload.request.method == "PATCH")
}
