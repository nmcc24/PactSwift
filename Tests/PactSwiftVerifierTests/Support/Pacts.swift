import Foundation

/// V3 pact files for the verifier tests, and the stub handlers that serve them.
enum Pacts {
  static let consumer = "VerifierTestConsumer"
  static let provider = "VerifierTestProvider"
  /// The provider's name, for callers where `provider` could also mean the stub handler function below.
  static let providerName: String = provider

  struct State: Sendable { var name: String; var paramsJSON: String? = nil }

  /// GET `path`, answered 200 with `{"id": <integer>, "name": <string>}` and `Content-Type: application/json`.
  struct Entry: Sendable {
    var description: String
    var states: [State] = []
    var path: String
  }

  static func pact(consumer: String = consumer, provider: String = provider, interactions: [Entry]) -> String {
    let body = interactions.map { entry in
      let states = entry.states.map { state in
        #"{"name": "\#(state.name)""# + (state.paramsJSON.map { #", "params": \#($0)"# } ?? "") + "}"
      }.joined(separator: ", ")
      return #"""
        {"description": "\#(entry.description)", "providerStates": [\#(states)],
         "request": {"method": "GET", "path": "\#(entry.path)"},
         "response": {"status": 200, "headers": {"Content-Type": "application/json"}, "body": {"id": 1, "name": "Mary"},
          "matchingRules": {"body": {"$.id": {"matchers": [{"match": "integer"}]}, "$.name": {"matchers": [{"match": "type"}]}}}}}
        """#
    }.joined(separator: ",\n")
    return #"""
      {"consumer": {"name": "\#(consumer)"}, "provider": {"name": "\#(provider)"},
       "interactions": [\#(body)],
       "metadata": {"pactSpecification": {"version": "3.0.0"}}}
      """#
  }

  static func user(consumer: String = consumer, provider: String = provider, states: [State] = []) -> String {
    pact(consumer: consumer, provider: provider,
         interactions: [Entry(description: "a request for user 1", states: states, path: "/users/1")])
  }

  static func write(_ text: String, named name: String, in directory: URL) throws -> URL {
    let url = directory.appending(path: name)
    try Data(text.utf8).write(to: url)
    return url
  }

  /// The provider: `GET /users/<n>` answers `status` with `body`; `POST /provider-states` answers 200 `{}`;
  /// `GET /pacts/user.json` serves `user()`; anything else 404.
  static func provider(status: Int = 200, body: String = #"{"id": 42, "name": "Ann"}"#)
    -> @Sendable (StubRequest) async -> StubResponse
  {
    { request in
      switch (request.method, request.path) {
      case ("GET", let path) where path.hasPrefix("/users/"): .json(status, body)
      case ("POST", "/provider-states"): .json(200, "{}")
      case ("GET", "/pacts/user.json"): .json(200, user())
      default: .json(404, #"{"error": "no route"}"#)
      }
    }
  }

  /// A Pact Broker with no pacts: the index links to the pacts-for-verification endpoint on the same host. The
  /// core first GETs that link, then POSTs to the resource's `self` link.
  static func broker() -> @Sendable (StubRequest) async -> StubResponse {
    { request in
      let host = request.headers["host"] ?? "127.0.0.1"
      switch request.method {
      case "GET" where request.path == "/":
        return .json(200, #"""
          {"_links": {"pb:provider-pacts-for-verification":
            {"href": "http://\#(host)/pacts/provider/{provider}/for-verification", "templated": true}}}
          """#, contentType: "application/hal+json")
      case "GET" where request.path.hasSuffix("/for-verification"):
        return .json(200, #"""
          {"_links": {"self": {"href": "http://\#(host)\#(request.path)"}}}
          """#, contentType: "application/hal+json")
      case "POST" where request.path.hasSuffix("/for-verification"):
        return .json(200, #"{"_embedded": {"pacts": []}}"#, contentType: "application/hal+json")
      default:
        return .json(404, "{}")
      }
    }
  }
}
