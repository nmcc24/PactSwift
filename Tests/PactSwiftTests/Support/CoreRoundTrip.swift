import Foundation
import PactFFI
import PactSwift
import Testing

/// A body that the Pact core must reject, with the path of the `BodyMismatch` it reports, such as `$.v[1]`.
struct ExpectedMismatch: Sendable {
  var body: String
  var path: String
}

/// What the Pact core wrote for the request of the round trip.
struct CoreResult: Sendable {
  /// The whole pact file.
  var pact: TestJSON
  /// `interactions[0].request.matchingRules.body`
  var rules: TestJSON?
  /// `interactions[0].request.generators.body`
  var generators: TestJSON?
}

/// Encodes `body`, hands it to the real Pact core, and checks what the core does with it:
///
/// 1. A mock server serves the pact. It must accept the pact's own example, and the pact file must hold that example.
/// 2. With `checkGeneratedReply`, a second server must accept the values that the core generated in its reply.
/// 3. Each body in `matching` is accepted, and each in `notMatching` is rejected at its path.
///
/// The body is encoded once, so a source with random examples gives the same values to the pact and to the request.
@discardableResult
func coreRoundTrip(
  _ body: PactValue,
  matching: [String] = [],
  notMatching: [ExpectedMismatch] = [],
  checkGeneratedReply: Bool = true,
  examples: ExampleSource = fixedSource(),
  sourceLocation: SourceLocation = #_sourceLocation
) async throws -> CoreResult {
  let (json, example) = try IntegrationJSON.bodyAndExample(body, examples: examples)
  let payload = corePayload(json: json)
  let expectedBody = try TestJSON.parse(example)

  let pact = try await coreTemporaryDirectory { directory in
    let served = try await coreServe(payload, sending: example, writingPactTo: directory)
    #expect(
      served.mismatches.isEmpty, "the pact's own example was rejected: \(served.mismatches)",
      sourceLocation: sourceLocation)
    #expect(served.allMatched, "the pact's own example did not match", sourceLocation: sourceLocation)
    #expect(served.reply.status == 200, "the pact's own example got status \(served.reply.status)", sourceLocation: sourceLocation)

    let written = try coreReadPact(at: directory.appending(path: "values-core.json"))
    #expect(
      written["interactions"]?.items?.first?["request"]?["body"] == expectedBody,
      "the pact file does not hold the example \(example)", sourceLocation: sourceLocation)

    if checkGeneratedReply {
      let replyText = String(decoding: served.reply.body, as: UTF8.self)
      let again = try await coreServe(payload, sending: replyText, writingPactTo: nil)
      #expect(
        again.mismatches.isEmpty, "the core's generated value was rejected: \(replyText) gave \(again.mismatches)",
        sourceLocation: sourceLocation)
    }
    return written
  }

  for text in matching {
    let served = try await coreServe(payload, sending: text, writingPactTo: nil)
    #expect(served.mismatches.isEmpty, "\(text) should match, got \(served.mismatches)", sourceLocation: sourceLocation)
    #expect(served.reply.status == 200, "\(text) got status \(served.reply.status)", sourceLocation: sourceLocation)
  }

  for expected in notMatching {
    let served = try await coreServe(payload, sending: expected.body, writingPactTo: nil)
    #expect(served.reply.status == 500, "\(expected.body) should be rejected", sourceLocation: sourceLocation)
    let details = served.mismatches.flatMap(\.details)
    #expect(
      details.contains { $0.type == "BodyMismatch" && $0.path == expected.path },
      "\(expected.body) should fail at \(expected.path), got \(details)", sourceLocation: sourceLocation)
  }

  let requestSide = pact["interactions"]?.items?.first?["request"]
  return CoreResult(pact: pact, rules: requestSide?["matchingRules"]?["body"], generators: requestSide?["generators"]?["body"])
}

private struct CoreReply: Sendable {
  var status: Int
  var body: Data
}

private struct CoreServed: Sendable {
  var reply: CoreReply
  var mismatches: [MismatchPayload]
  var allMatched: Bool
}

/// The request and the response both hold the body, so the core's response generators run too.
private func corePayload(json: String) -> InteractionPayload {
  let body = BodyPayload(contentType: "application/json", contents: json)
  return InteractionPayload(
    description: "round trip",
    request: RequestPayload(method: "POST", path: "/round-trip", body: body),
    response: ResponsePayload(status: 200, body: body))
}

private func coreTemporaryDirectory<T>(_ work: (URL) async throws -> T) async throws -> T {
  let directory = FileManager.default.temporaryDirectory
    .appending(path: "pactswift-core-\(UUID().uuidString)", directoryHint: .isDirectory)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: directory) }
  return try await work(directory)
}

private func corePost(port: UInt16, body: String) async throws -> CoreReply {
  guard let url = URL(string: "http://127.0.0.1:\(port)/round-trip") else { throw URLError(.badURL) }
  var message = URLRequest(url: url)
  message.httpMethod = "POST"
  message.timeoutInterval = 30
  message.setValue("application/json", forHTTPHeaderField: "Content-Type")
  message.httpBody = Data(body.utf8)
  let session = URLSession(configuration: .ephemeral)
  defer { session.finishTasksAndInvalidate() }
  let (data, response) = try await session.data(for: message)
  guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
  return CoreReply(status: http.statusCode, body: data)
}

private func coreReadPact(at url: URL) throws -> TestJSON {
  try JSONDecoder().decode(TestJSON.self, from: Data(contentsOf: url))
}

/// Starts a server on the core's executor.
@PactCoreActor
private func coreStart(_ payload: InteractionPayload) throws -> RunningServer {
  let handle = try PactHandle(consumer: "values", provider: "core", pactSwiftVersion: "2.0.0-dev")
  try handle.add(payload)
  return try handle.start(tls: false)
}

/// Sends one body to the server, and reads the mismatches after the response. Reading them after the await keeps the
/// noncopyable server alive for the whole request.
private func coreExchange(
  _ server: borrowing RunningServer,
  sending body: String,
  writingPactTo directory: URL?,
  isolation: isolated (any Actor)? = #isolation
) async throws -> CoreServed {
  if let directory { try await server.writePact(to: directory.path, overwrite: true) }
  let clock = ContinuousClock()
  let start = clock.now
  let reply: CoreReply
  do {
    reply = try await corePost(port: server.port, body: body)
  } catch let error as URLError where error.code != .cancelled && error.code != .badServerResponse {
    // Only a transport failure reads as a stall. Cancellation and a reply that is not HTTP propagate as they are.
    let elapsed = clock.now - start
    let matched = await server.allRequestsMatched
    let kinds = (try? await server.mismatches())?.map { String(describing: $0.kind) }
    throw CoreRequestFailed(
      port: server.port, elapsed: elapsed, allRequestsMatched: matched, mismatchKinds: kinds, underlying: error)
  }
  let mismatches = try await server.mismatches()
  let matched = await server.allRequestsMatched
  return CoreServed(reply: reply, mismatches: mismatches, allMatched: matched)
}

/// A round-trip request that failed, with what the core saw of it.
private struct CoreRequestFailed: Error, CustomStringConvertible {
  var port: UInt16
  var elapsed: Duration
  var allRequestsMatched: Bool
  /// nil when the mismatches could not be read.
  var mismatchKinds: [String]?
  var underlying: any Error

  var description: String {
    let seen: String
    if allRequestsMatched {
      seen = "handled and matched the request, so the stall came after its response"
    } else if let kinds = mismatchKinds, kinds.isEmpty {
      seen = "no mismatches yet not matched, so which side stalled is unknown"
    } else if let kinds = mismatchKinds {
      seen =
        kinds.allSatisfy { $0 == "missingRequest" }
        ? "not seen the request (only missing-request), so it stalled before the core's handler: accept or scheduling"
        : "seen the request (\(kinds)), so it stalled after the core's handler"
    } else {
      seen = "no readable mismatches (the mismatch read failed), so which side stalled is unknown"
    }
    return "POST /round-trip to 127.0.0.1:\(port) failed after \(elapsed): \(underlying). The core had \(seen)"
  }
}

/// Starts a server for the pact, sends one body to it, and shuts the server down on every path.
private func coreServe(
  _ payload: InteractionPayload,
  sending body: String,
  writingPactTo directory: URL?
) async throws -> CoreServed {
  let server = try await coreStart(payload)
  let outcome: Result<CoreServed, any Error>
  do {
    outcome = .success(try await coreExchange(server, sending: body, writingPactTo: directory))
  } catch {
    outcome = .failure(error)
  }
  await server.shutdown()
  return try outcome.get()
}
