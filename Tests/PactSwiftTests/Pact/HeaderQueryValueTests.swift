import Foundation
import PactFFI
import PactSwift
import Testing

private struct Row: Sendable, CustomTestStringConvertible {
  let label: String
  /// The value as the test writes it.
  let text: String
  /// The header that carries it.
  let header: String
  /// What the pact file and the wire hold in a header: the core trims header values.
  var inHeader: String { text.trimmingCharacters(in: .whitespaces) }
  /// What the pact file and the wire hold in a query value: exactly the text.
  var inQuery: String { text }
  var testDescription: String { label }
}

private enum Place: String, Sendable, CaseIterable, CustomTestStringConvertible {
  case requestHeader, requestQuery, responseHeader
  var testDescription: String { rawValue }
}

private let rows: [Row] = [
  Row(label: "object", text: #"{"page":1}"#, header: "X-Value"),
  Row(label: "leading space", text: #" {"a":1}"#, header: "X-Value"),
  Row(label: "empty object", text: "{}", header: "X-Value"),
  Row(label: "value member", text: #"{"value":"x"}"#, header: "X-Value"),
  Row(label: "value array", text: #"{"value":["a","b"]}"#, header: "X-Value"),
  Row(label: "matcher key", text: #"{"pact:matcher:type":"type"}"#, header: "X-Value"),
  Row(label: "quoted ETag", text: #""abc""#, header: "ETag"),
  Row(label: "Accept list", text: "a, b", header: "Accept"),
  Row(label: "empty", text: "", header: "X-Value"),
  Row(label: "quote and backslash", text: #"a"b\c"#, header: "X-Value"),
  Row(label: "tab", text: "a\tb", header: "X-Value"),
  Row(label: "non-ASCII", text: "héllo ☃", header: "X-Value"),
]

/// The rows that also cross the wire. The empty string's request-header and query legs, and the escaped characters
/// (a backslash, a tab, non-ASCII text), are checked in the pact file only.
private let wireRows: [Row] = rows.filter { !["empty", "quote and backslash", "tab", "non-ASCII"].contains($0.label) }

private func interaction(_ row: Row, at place: Place) -> Interaction {
  let base = Interaction("value as written")
  switch place {
  case .requestHeader:
    return base
      .withRequest(method: .get, path: "/values", headers: [row.header: .string(row.text)])
      .willRespondWith(status: 200)
  case .requestQuery:
    return base
      .withRequest(method: .get, path: "/values", query: ["q": [.string(row.text)]])
      .willRespondWith(status: 200)
  case .responseHeader:
    return base
      .withRequest(method: .get, path: "/values")
      .willRespondWith(status: 200, headers: [row.header: .string(row.text)])
  }
}

/// Writes `web-users.json` from the core, with no HTTP: the core writes the file before any request.
@PactCoreActor
private func writeFile(for interaction: Interaction, in directory: URL) async throws {
  let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: "test")
  try handle.add(payloadOf(interaction))
  let server = try handle.start(tls: false)
  do {
    try RunningServer.writePact(port: server.port, to: directory.path, overwrite: true)
  } catch {
    await server.shutdown()
    throw error
  }
  await server.shutdown()
}

/// Asserts what the pact file holds for the row at the place, and that no matching rule was added for it.
private func expectFile(_ pact: TestJSON, _ row: Row, _ place: Place, sourceLocation: SourceLocation = #_sourceLocation) {
  let entry = pact["interactions"]?.items?.first
  switch place {
  case .requestHeader:
    let part = entry?["request"]
    #expect(
      part?["headers"]?[row.header]?.string == row.inHeader,
      "request: \(String(describing: part))",
      sourceLocation: sourceLocation
    )
    #expect(
      part?["matchingRules"]?["header"] == nil,
      "request: \(String(describing: part))",
      sourceLocation: sourceLocation
    )
  case .requestQuery:
    let part = entry?["request"]
    #expect(
      part?["query"]?["q"] == .array([.string(row.inQuery)]),
      "request: \(String(describing: part))",
      sourceLocation: sourceLocation
    )
    #expect(
      part?["matchingRules"]?["query"] == nil,
      "request: \(String(describing: part))",
      sourceLocation: sourceLocation
    )
  case .responseHeader:
    let part = entry?["response"]
    #expect(
      part?["headers"]?[row.header]?.string == row.inHeader,
      "response: \(String(describing: part))",
      sourceLocation: sourceLocation
    )
    #expect(
      part?["matchingRules"]?["header"] == nil,
      "response: \(String(describing: part))",
      sourceLocation: sourceLocation
    )
  }
}

/// `GET /values` to the mock server, carrying the row at the place, and the row's header of the reply.
private func exchange(
  _ server: MockServer,
  _ row: Row,
  _ place: Place
) async throws -> (status: Int, header: String?) {
  var components = URLComponents(url: server.baseURL.appending(path: "values"), resolvingAgainstBaseURL: false)
  if place == .requestQuery {
    guard let encoded = row.text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else {
      throw URLError(.badURL)
    }
    components?.percentEncodedQuery = "q=" + encoded
  }
  guard let url = components?.url else { throw URLError(.badURL) }
  var urlRequest = URLRequest(url: url)
  if place == .requestHeader { urlRequest.setValue(row.text, forHTTPHeaderField: row.header) }
  let session = URLSession(configuration: .ephemeral)
  defer { session.finishTasksAndInvalidate() }
  let (_, response) = try await session.data(for: urlRequest)
  guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
  return (http.statusCode, http.value(forHTTPHeaderField: row.header))
}

@Suite("Header and query values", .timeLimit(.minutes(2)))
struct HeaderQueryValueTests {
  @Test(arguments: rows, Place.allCases)
  fileprivate func theCoreWritesTheValueAsGiven(_ row: Row, _ place: Place) async throws {
    try await withTemporaryDirectory { directory in
      try await writeFile(for: interaction(row, at: place), in: directory)
      let pact = try readPact(in: directory, consumer: "web", provider: "users")
      expectFile(pact, row, place)
    }
  }

  @Test(arguments: wireRows, Place.allCases)
  fileprivate func theValueCrossesTheWireAsWritten(_ row: Row, _ place: Place) async throws {
    try await withTemporaryDirectory { directory in
      let reply = try await makePact(directory).run(interaction(row, at: place)) { server in
        try await exchange(server, row, place)
      }
      #expect(reply.status == 200)
      if place == .responseHeader {
        #expect(reply.header == row.inHeader)
      }
      let pact = try readPact(in: directory, consumer: "web", provider: "users")
      expectFile(pact, row, place)
    }
  }

  @Test func theEmptyResponseHeaderCrossesTheWire() async throws {
    let row = Row(label: "empty", text: "", header: "X-Value")
    try await withTemporaryDirectory { directory in
      let reply = try await makePact(directory).run(interaction(row, at: .responseHeader)) { server in
        try await exchange(server, row, .responseHeader)
      }
      #expect(reply.status == 200)
      #expect(reply.header == "")
    }
  }

  @Test func aMatcherIsStillReadAsAMatcher() async throws {
    let matched = Interaction("value as written")
      .withRequest(method: .get, path: "/values", headers: ["X-Value": .like(#"{"page":1}"#)])
      .willRespondWith(status: 200)
    try await withTemporaryDirectory { directory in
      try await writeFile(for: matched, in: directory)
      let pact = try readPact(in: directory, consumer: "web", provider: "users")
      let request = pact["interactions"]?.items?.first?["request"]
      #expect(request?["headers"]?["X-Value"]?.string == #"{"page":1}"#, "request: \(String(describing: request))")
      let rule = request?["matchingRules"]?["header"]?["X-Value"]
      #expect(rule != nil, "request: \(String(describing: request))")
      #expect(
        rule?["matchers"]?.items?.first?["match"]?.string == "type",
        "request: \(String(describing: request))"
      )
    }
  }

  @Test func aQueryMatcherIsStillReadAsAMatcher() async throws {
    let matched = Interaction("value as written")
      .withRequest(method: .get, path: "/values", query: ["q": [.like(#"{"page":1}"#)]])
      .willRespondWith(status: 200)
    try await withTemporaryDirectory { directory in
      try await writeFile(for: matched, in: directory)
      let pact = try readPact(in: directory, consumer: "web", provider: "users")
      let request = pact["interactions"]?.items?.first?["request"]
      #expect(
        request?["query"]?["q"] == .array([.string(#"{"page":1}"#)]),
        "request: \(String(describing: request))"
      )
      let rule = request?["matchingRules"]?["query"]?["q"]
      #expect(rule != nil, "request: \(String(describing: request))")
      #expect(
        rule?["matchers"]?.items?.first?["match"]?.string == "type",
        "request: \(String(describing: request))"
      )
    }
  }

  @Test func aJSONLookingQueryValueAfterTheFirstIsWrittenAsGiven() async throws {
    let several = Interaction("value as written")
      .withRequest(method: .get, path: "/values", query: ["q": ["x", .string(#"{"page":1}"#)]])
      .willRespondWith(status: 200)
    try await withTemporaryDirectory { directory in
      try await writeFile(for: several, in: directory)
      let pact = try readPact(in: directory, consumer: "web", provider: "users")
      let request = pact["interactions"]?.items?.first?["request"]
      #expect(
        request?["query"]?["q"] == .array([.string("x"), .string(#"{"page":1}"#)]),
        "request: \(String(describing: request))"
      )
      #expect(request?["matchingRules"]?["query"] == nil, "request: \(String(describing: request))")
    }
  }
}
