import Foundation
import PactSwift
import Testing

private let jsonHeaders: [String: PactValue] = ["Content-Type": "application/json"]

/// The request carries the fixed examples, so that the interaction matches. The kinds that write a number or a
/// boolean go in the bodies only, as in the golden cases. The string kinds go in the bodies, a header and a query.
private func generatorInteraction() -> Interaction {
  let strings: [String: PactValue] = [
    "hex": .randomHexadecimal(),
    "str": .randomString(),
    "uuid": .randomUUID(),
    "date": .randomDate(),
    "time": .randomTime(),
    "dateTime": .randomDateTime(),
    "regex": .randomString(regex: #"\d{3}"#, example: "456"),
  ]
  var body = strings
  body["int"] = PactValue.randomInt()
  body["intRange"] = PactValue.randomInt(min: 10, max: 99)
  body["decimal"] = PactValue.randomDecimal()
  body["bool"] = PactValue.randomBool()
  var headers = jsonHeaders
  var query: [String: [PactValue]] = [:]
  for (name, value) in strings {
    headers["X-" + name] = value
    query[name] = [value]
  }
  return Interaction("every generator")
    .withRequest(method: .post, path: "/everything", query: query, headers: headers, body: .object(body))
    .willRespondWith(status: 200, headers: jsonHeaders, body: .object(body))
}

/// The request that the interaction expects, with the fixed example of each generator.
private func matchingCall(_ server: MockServer) async throws -> HTTPReply {
  let values: [(name: String, text: String)] = [
    ("hex", "01234567"), ("str", "abcdefghijklmnopqrst"), ("uuid", "00000000-0000-4000-8000-000000000000"),
    ("date", "2000-02-03"), ("time", "16:05:06Z"), ("dateTime", "2000-02-03T16:05:06Z"), ("regex", "456"),
  ]
  var headers = ["Content-Type": "application/json"]
  var query: [String] = []
  for (name, text) in values {
    headers["X-" + name] = text
    query.append("\(name)=\(text)")
  }
  let body = #"{"bool":true,"date":"2000-02-03","dateTime":"2000-02-03T16:05:06Z","decimal":1.23456,"#
    + #""hex":"01234567","int":0,"intRange":10,"regex":"456","str":"abcdefghijklmnopqrst","#
    + #""time":"16:05:06Z","uuid":"00000000-0000-4000-8000-000000000000"}"#
  return try await call(
    server, "/everything?" + query.joined(separator: "&"), method: "POST", headers: headers, body: body)
}

/// Runs the interaction once in a fresh directory and returns the pact file the core wrote.
private func writtenFile() async throws -> Data {
  try await withTemporaryDirectory { directory in
    let reply = try await makePact(directory).run(generatorInteraction()) { server in
      try await matchingCall(server)
    }
    #expect(reply.status == 200)
    return try Data(contentsOf: directory.appending(path: "web-users.json"))
  }
}

/// The examples that generators write, through the real Pact core. Each test has its own directories, so the suite
/// is not serialized.
@Suite("Fixed examples through the core", .timeLimit(.minutes(2)))
struct FixedExampleRunTests {
  /// Two runs write the same file, byte for byte. The metadata holds nothing that differs between runs (to be
  /// confirmed on the Mac build), so the whole file is compared. If the files differ only in the key order of
  /// `generators` or `matchingRules`, that is the core's map order, and the fallback is to compare parsed JSON.
  @Test func twoRunsWriteTheSameFile() async throws {
    let first = try await writtenFile()
    let second = try await writtenFile()
    #expect(first == second)
    #expect(!first.isEmpty)
  }

  /// The pact file holds the fixed example, and the mock server still answers with a value that it generates.
  @Test func theCoreStillGeneratesAtRunTime() async throws {
    let fixed = "00000000-0000-4000-8000-000000000000"
    let interaction = Interaction("a generated id")
      .withRequest(method: .get, path: "/id")
      .willRespondWith(status: 200, headers: jsonHeaders, body: ["id": .randomUUID()])
    try await withTemporaryDirectory { directory in
      let reply = try await makePact(directory).run(interaction) { server in
        try await call(server, "/id")
      }
      let received = try #require(try reply.json()["id"]?.string)
      #expect(received != fixed, "the core answered with the example")
      #expect(UUID(uuidString: received) != nil)

      let pact = try readPact(in: directory, consumer: "web", provider: "users")
      let written = pact.interaction("a generated id")?["response"]?["body"]?["id"]?.string
      #expect(written == fixed)
    }
  }
}
