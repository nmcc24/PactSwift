import PactFFI
import PactSwift
import Testing

private func requestWith(headers: [String: PactValue] = [:], body: PactValue?) -> Interaction {
  Interaction("body")
    .withRequest(method: .post, path: "/x", headers: headers, body: body)
    .willRespondWith(status: 200)
}

@Test(.timeLimit(.minutes(2))) func noHeaderGivesJSON() throws {
  let payload = try payloadOf(requestWith(body: ["a": 1]))
  let body = try #require(payload.request.body)
  #expect(body.contentType == "application/json")
  #expect(body.contents == #"{"a":1}"#)
}

@Test(.timeLimit(.minutes(2)), arguments: [
  "application/json",
  "application/hal+json; charset=utf-8",
  "application/json-patch+json",
  "application/graphql",
  " Application/JSON ; charset=utf-8",
])
func jsonContentTypesGiveJSON(contentType: String) throws {
  let interaction = requestWith(headers: ["Content-Type": .string(contentType)], body: ["a": .like(1)])
  let payload = try payloadOf(interaction)
  let body = try #require(payload.request.body)
  #expect(body.contentType == contentType)
  #expect(body.contents == #"{"a":{"pact:matcher:type":"type","value":1}}"#)
}

@Test(.timeLimit(.minutes(2))) func textJSONWithAnObjectIsRejected() {
  let interaction = requestWith(headers: ["Content-Type": "text/json"], body: ["a": 1])
  #expect(
    rejection(of: interaction)
      == "request body: a body with Content-Type text/json must be a plain string; matchers apply to JSON bodies only"
  )
}

@Test(.timeLimit(.minutes(2))) func textPlainWithAStringIsRawText() throws {
  let interaction = requestWith(headers: ["Content-Type": "text/plain"], body: "hello")
  let payload = try payloadOf(interaction)
  let body = try #require(payload.request.body)
  #expect(body.contentType == "text/plain")
  #expect(body.contents == "hello")
}

@Test(.timeLimit(.minutes(2))) func textPlainWithAnObjectIsRejected() {
  let interaction = requestWith(headers: ["Content-Type": "text/plain"], body: ["a": 1])
  #expect(rejection(of: interaction)?.hasPrefix("request body: a body with Content-Type text/plain must be") == true)
}

@Test(.timeLimit(.minutes(2))) func matcherValuedHeaderGivesJSON() throws {
  let header = PactValue.regex("application/.*", example: "application/json")
  let payload = try payloadOf(requestWith(headers: ["Content-Type": header], body: ["a": 1]))
  let body = try #require(payload.request.body)
  #expect(body.contentType == "application/json")
  #expect(body.contents == #"{"a":1}"#)
  #expect(payload.request.headers.map(\.name) == ["Content-Type"])
}

@Test(.timeLimit(.minutes(2))) func contentTypeIsEmittedCanonically() throws {
  let interaction = requestWith(headers: ["content-type": "text/plain", "X-Other": "1"], body: "hello")
  let payload = try payloadOf(interaction)
  #expect(payload.request.headers.map(\.name) == ["Content-Type", "X-Other"])
  #expect(payload.request.headers.first?.values == [#"{"value":"text/plain"}"#])
}

@Test(.timeLimit(.minutes(2))) func noBodyGivesNil() throws {
  let payload = try payloadOf(requestWith(headers: ["Content-Type": "application/json"], body: nil))
  #expect(payload.request.body == nil)
  #expect(payload.response.body == nil)
}

@Test(.timeLimit(.minutes(2))) func responseBodiesFollowTheSameRules() throws {
  let interaction = ping().willRespondWith(status: 200, headers: ["content-type": "text/plain"], body: "bye")
  let response = try payloadOf(interaction).response
  #expect(response.body?.contents == "bye")
  #expect(response.body?.contentType == "text/plain")
  #expect(response.headers.map(\.name) == ["Content-Type"])
}
