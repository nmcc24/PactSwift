import Foundation
import PactSwift
import Testing

private func firstInteraction(_ pact: TestJSON) -> TestJSON? {
  pact["interactions"]?.items?.first
}

@Test func stringValuesInHeaderQueryAndPath() async throws {
  let interaction = Interaction("string values")
    .withRequest(
      method: .get,
      path: "/things/42",
      query: [
        "plain": ["x"],
        "count": [.integerLike(123)],
        "limit": [.randomInt()],
        "flag": [true],
      ],
      headers: [
        "X-Plain": "p",
        "X-Regex": .regex("[a-z]+", example: "abc"),
        "X-Id": .randomUUID(),
        "X-Code": .randomString(regex: #"\d{3}"#),
      ]
    )
    .willRespondWith(status: 200)
  let headers = [
    "X-Plain": "p",
    "X-Regex": "hello",
    "X-Id": "E621E1F8-C36C-495A-93FC-0C247A3E6E5F",
    "X-Code": "456",
  ]
  let matching = Probe(method: "GET", path: "/things/42?plain=x&count=7&limit=5&flag=true", headers: headers)
  var badHeader = matching
  badHeader.headers["X-Code"] = "abc"
  var badQuery = matching
  badQuery.path = "/things/42?plain=x&count=seven&limit=5&flag=true"

  try await roundTrip(interaction, matching: matching, notMatching: badHeader, expectedDetail: "HeaderMismatch")
  try await roundTrip(interaction, matching: matching, notMatching: badQuery, expectedDetail: "QueryMismatch")
}

@Test func queryWithoutValue() async throws {
  let interaction = Interaction("query without a value")
    .withRequest(method: .get, path: "/flags", query: ["flag": [.null]])
    .willRespondWith(status: 200)
  try await roundTrip(
    interaction,
    matching: Probe(method: "GET", path: "/flags?flag"),
    notMatching: nil,
    expectedDetail: nil
  )
}

@Test func plainMultiValueQuery() async throws {
  let interaction = Interaction("multi-value query")
    .withRequest(method: .get, path: "/tags", query: ["tag": ["a", "b"]])
    .willRespondWith(status: 200)
  try await roundTrip(
    interaction,
    matching: Probe(method: "GET", path: "/tags?tag=a&tag=b"),
    notMatching: Probe(method: "GET", path: "/tags?tag=a"),
    expectedDetail: "QueryMismatch"
  )
}

@Test func fromProviderStateAtThePath() async throws {
  let interaction = Interaction("path from a provider state")
    .given("a user exists", ["id": 1])
    .withRequest(method: .get, path: .fromProviderState("/users/${id}", example: "/users/1"))
    .willRespondWith(status: 200)
  let written = try await roundTrip(
    interaction,
    matching: Probe(method: "GET", path: "/users/1"),
    notMatching: nil,
    expectedDetail: nil
  )
  let request = firstInteraction(written)?["request"]
  #expect(request?["generators"]?["path"]?["type"]?.string == "ProviderState")
  #expect(request?["generators"]?["path"]?["expression"]?.string == "/users/${id}")
  // The path matching rule the core wrote is recorded in the pull request.
  print("PACTSWIFT_SMOKE path matchingRules: \(String(describing: request?["matchingRules"]))")
}

@Test func plainTextBody() async throws {
  let interaction = Interaction("plain text")
    .withRequest(method: .post, path: "/text", headers: ["Content-Type": "text/plain"], body: .string("hello"))
    .willRespondWith(status: 200)
  func probe(_ text: String) -> Probe {
    Probe(method: "POST", path: "/text", headers: ["Content-Type": "text/plain"], body: text)
  }
  try await roundTrip(
    interaction,
    matching: probe("hello"),
    notMatching: probe("bye"),
    expectedDetail: "BodyMismatch"
  )
}
