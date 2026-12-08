/// An HTTP method. The raw value is what the pact file holds.
///
/// `HTTPMethod` is a common name (Alamofire has one). A client that imports both modules writes
/// `PactSwift.HTTPMethod`. In 1.x this type was `PactHTTPMethod`.
///
/// This enum may gain cases in a 2.x release: a `switch` over it outside PactSwift needs `@unknown default`, and
/// `allCases` may grow.
@nonexhaustive
public enum HTTPMethod: String, Sendable, Hashable, CaseIterable {
  case get = "GET", head = "HEAD", post = "POST", put = "PUT", patch = "PATCH"
  case delete = "DELETE", trace = "TRACE", connect = "CONNECT", options = "OPTIONS"
}

/// A state the provider must be in for an interaction to make sense.
public struct ProviderState: Sendable, Hashable {
  public let name: String
  /// Plain values only. `run` throws ``PactError/invalidInteraction(description:reason:)`` for a matcher or a
  /// generator.
  public let params: [String: PactValue]

  public init(_ name: String, params: [String: PactValue] = [:]) {
    self.name = name
    self.params = params
  }
}

struct RequestSpec: Sendable, Hashable {
  var method: HTTPMethod
  var path: PactValue
  var query: [String: [PactValue]]
  var headers: [String: PactValue]
  var body: PactValue?
}

struct ResponseSpec: Sendable, Hashable {
  var status: Int
  var headers: [String: PactValue]
  var body: PactValue?
}

/// One request and the response the provider gives to it, as a plain value.
///
/// The builders never throw. Every check happens when the interaction is given to `Pact.run`,
/// which throws ``PactError/invalidInteraction(description:reason:)`` naming what is wrong.
public struct Interaction: Sendable, Hashable {
  public let description: String
  var states: [ProviderState] = []
  var request: RequestSpec?
  var response: ResponseSpec?

  public init(_ description: String) {
    self.description = description
  }

  /// Appends a provider state.
  public func given(_ state: String, _ params: [String: PactValue] = [:]) -> Interaction {
    given([ProviderState(state, params: params)])
  }

  /// Appends provider states.
  public func given(_ states: ProviderState...) -> Interaction {
    given(states)
  }

  /// Appends provider states.
  public func given(_ states: [ProviderState]) -> Interaction {
    var copy = self
    copy.states.append(contentsOf: states)
    return copy
  }

  /// Sets the request, replacing an earlier one.
  ///
  /// - The core adds a `Content-Type` header to a request with a body (as 1.x did), so the consumer must send
  ///   one that matches.
  /// - Header values are trimmed, and for the core's multi-value headers (such as `Accept`) a plain value is split
  ///   on `,`: `"a, b"` becomes two values. A `.regex` in a header is checked the way the core matches it: on the
  ///   trimmed value, and for those multi-value headers on each trimmed element.
  /// - A header name, in a request or a response, may hold only letters, digits, the symbols `!#$%&'*+-.^_|~` and the backtick
  ///   (an RFC 9110 token), and a header value cannot hold a control character other than tab (a plain value, or the example of
  ///   a matcher or generator): `run` throws for a name such as `"X Y"` or `"X:Y"`, and for a value with a line
  ///   break. Tabs are allowed. Non-ASCII text in a value is not rejected, but the Pact core answers a request whose
  ///   header value holds non-ASCII bytes with 500 and records no mismatch (see `run`).
  /// - Only one value of a query parameter can carry a matcher or generator.
  /// - A `Content-Type` header with a plain value decides the body: a JSON type (`application/json`,
  ///   `application/*+json`, `application/graphql`) takes any value, any other type needs a plain string body.
  ///   XML types are read by the core as its XML format and are not tested here.
  /// - A `Content-Type` header given as a matcher or generator does not decide the body: a body is then sent as
  ///   JSON, so its example must be a JSON type, or `run` throws. Give it a JSON example (for
  ///   ``PactValue/includes(_:combine:generate:)``, pass `generate:`), or give `Content-Type` as a plain value. A
  ///   plain `Content-Type` that is not a string throws when there is a body.
  /// - `path` is a string that starts with `/`, or a matcher whose example starts with `/`. A
  ///   ``PactValue/fromProviderState(_:example:)`` expression that holds `${` starts with `/` or `${`; a bare
  ///   parameter name is not judged. The path is matched exactly as the client sends it, percent-encoded (`/a%20b`,
  ///   `/caf%C3%A9`; `%3F` and `%23` are allowed). A `?` or `#` in a plain path, in the example of a matcher at the
  ///   path, or in a `fromProviderState` expression that holds `${` throws: give query parameters as `query:`, and
  ///   leave out the fragment, which a client never sends. A space, a control character or non-ASCII text in a
  ///   plain path or in the example of a matcher at the path throws too, with the percent-encoded spelling to use
  ///   instead. A generator function (`randomInt` to `dateTimeExpression`) at the path, also
  ///   inside a matcher, throws: the mock server matches the path by equality on its example, and the provider is
  ///   sent a newly generated path. Use ``PactValue/regex(_:example:)`` or
  ///   ``PactValue/fromProviderState(_:example:)``. A `randomString(regex:example:)` at `Content-Type` is checked on
  ///   its example; the values that the core generates at run time from the pattern are not judged, so keep the
  ///   pattern to JSON types.
  public func withRequest(
    method: HTTPMethod,
    path: PactValue,
    query: [String: [PactValue]] = [:],
    headers: [String: PactValue] = [:],
    body: PactValue? = nil
  ) -> Interaction {
    var copy = self
    copy.request = RequestSpec(method: method, path: path, query: query, headers: headers, body: body)
    return copy
  }

  /// Sets the response, replacing an earlier one. The `Content-Type` rules of
  /// ``withRequest(method:path:query:headers:body:)`` apply.
  public func willRespondWith(
    status: Int,
    headers: [String: PactValue] = [:],
    body: PactValue? = nil
  ) -> Interaction {
    var copy = self
    copy.response = ResponseSpec(status: status, headers: headers, body: body)
    return copy
  }
}
