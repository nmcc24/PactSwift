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

  static let consumerVersionPath = "/pacts/provider/\(providerName)/consumer/\(consumer)/pact-version/stub"
  /// Where the core posts the result of a verification of the pact `publishingBroker` serves.
  static let verificationResultsPath = "\(consumerVersionPath)/verification-results"

  /// Where the core puts the provider's version on a branch, and its tags, before it posts a result.
  static let providerPath = "/pacticipants/\(providerName)"
  static func providerBranchVersionPath(branch: String, version: String) -> String {
    "\(providerPath)/branches/\(branch)/versions/\(version)"
  }
  static func providerVersionTagPath(version: String, tag: String) -> String {
    "\(providerPath)/versions/\(version)/tags/\(tag)"
  }

  /// A Pact Broker with one pact to verify, which also accepts the verification result. The core GETs the index, GETs
  /// and then POSTs the for-verification resource, GETs the pact the POST names, and posts the result to the
  /// `pb:publish-verification-results` link in that pact's `_links`. The result's POST gets `resultsStatus` (201 by
  /// default) and `{}`.
  /// With a provider branch or tags, the core first GETs the provider at the pact's `pb:provider` link, then PUTs the
  /// version on the branch at its `pb:branch-version` link and each tag at its `pb:version-tag` link (GETting the
  /// provider again before the tags); each PUT gets `200 {}`.
  static func publishingBroker(
    pact: String, resultsStatus: Int = 201
  ) -> @Sendable (StubRequest) async -> StubResponse {
    // The pact's text becomes the body of the pact resource, with the broker's links spliced in as its first key.
    precondition(pact.first == "{", "the pact must be a JSON object")
    return { request in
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
        return .json(200, #"""
          {"_embedded": {"pacts": [{"shortDescription": "latest",
            "verificationProperties": {"pending": false, "notices": []},
            "_links": {"self": {"href": "http://\#(host)\#(consumerVersionPath)", "name": "stub"}}}]}}
          """#, contentType: "application/hal+json")
      case "GET" where request.path == consumerVersionPath:
        // The pact's own JSON object, with the broker's links as its first key.
        let links = #"""
          "_links": {"self": {"href": "http://\#(host)\#(consumerVersionPath)"},
            "pb:provider": {"href": "http://\#(host)\#(providerPath)"},
            "pb:publish-verification-results": {"href": "http://\#(host)\#(verificationResultsPath)"}},
          """#
        return .json(200, "{" + links + String(pact.dropFirst()), contentType: "application/hal+json")
      case "POST" where request.path == verificationResultsPath:
        return .json(resultsStatus, "{}", contentType: "application/hal+json")
      case "GET" where request.path == providerPath:
        return .json(200, #"""
          {"name": "\#(providerName)", "_links": {"self": {"href": "http://\#(host)\#(providerPath)"},
            "pb:branch-version":
              {"href": "http://\#(host)\#(providerPath)/branches/{branch}/versions/{version}", "templated": true},
            "pb:version-tag":
              {"href": "http://\#(host)\#(providerPath)/versions/{version}/tags/{tag}", "templated": true}}}
          """#, contentType: "application/hal+json")
      case "PUT" where request.path.hasPrefix(providerPath + "/"):
        return .json(200, "{}", contentType: "application/hal+json")
      default:
        return .json(404, "{}")
      }
    }
  }
}
