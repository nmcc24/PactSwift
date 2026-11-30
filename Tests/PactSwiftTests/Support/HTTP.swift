import Foundation
import PactFFI
import PactSwift
import Testing

/// A directory that is removed when `body` ends, so every test has its own.
func withTemporaryDirectory<T>(_ body: (URL) async throws -> T) async throws -> T {
  let directory = FileManager.default.temporaryDirectory
    .appending(path: "pactswift-\(UUID().uuidString)", directoryHint: .isDirectory)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: directory) }
  return try await body(directory)
}

/// Accepts the mock server's self-signed certificate for 127.0.0.1 and nothing else.
final class LoopbackTrustDelegate: NSObject, URLSessionDelegate, Sendable {
  func urlSession(
    _ session: URLSession,
    didReceive challenge: URLAuthenticationChallenge
  ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
    let space = challenge.protectionSpace
    guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
      space.host == "127.0.0.1",
      let trust = space.serverTrust
    else {
      return (.performDefaultHandling, nil)
    }
    return (.useCredential, URLCredential(trust: trust))
  }
}

struct HTTPReply: Sendable {
  var status: Int
  var body: Data

  var text: String { String(decoding: body, as: UTF8.self) }
}

func send(_ urlRequest: URLRequest, trustingLoopback: Bool = false) async throws -> HTTPReply {
  let session =
    trustingLoopback
    ? URLSession(configuration: .ephemeral, delegate: LoopbackTrustDelegate(), delegateQueue: nil)
    : URLSession(configuration: .ephemeral)
  defer { session.finishTasksAndInvalidate() }
  let (body, response) = try await session.data(for: urlRequest)
  guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
  return HTTPReply(status: http.statusCode, body: body)
}

func request(
  _ method: String,
  _ url: String,
  headers: [String: String] = [:],
  body: String? = nil
) throws -> URLRequest {
  guard let url = URL(string: url) else { throw URLError(.badURL) }
  var built = URLRequest(url: url)
  built.httpMethod = method
  for (name, value) in headers { built.setValue(value, forHTTPHeaderField: name) }
  built.httpBody = body.map { Data($0.utf8) }
  return built
}

/// Sends `method path` (the path may carry a query string) to the mock server.
func call(
  _ server: MockServer,
  _ path: String,
  method: String = "GET",
  headers: [String: String] = [:],
  body: String? = nil
) async throws -> HTTPReply {
  try await send(
    request(method, server.baseURL.absoluteString + path, headers: headers, body: body),
    trustingLoopback: server.transport == .https
  )
}

/// The pact file, parsed.
func readPact(at url: URL) throws -> TestJSON {
  try JSONDecoder().decode(TestJSON.self, from: Data(contentsOf: url))
}

extension TestJSON {
  /// The descriptions of the interactions, sorted.
  var interactionDescriptions: [String] {
    (self["interactions"]?.items ?? []).compactMap { $0["description"]?.string }.sorted()
  }
}

/// A pact file that the core wrote, with one interaction, as a stale file to merge into or to replace.
func seedPact(in directory: URL, consumer: String, provider: String, description: String) throws {
  let handle = try PactHandle(consumer: consumer, provider: provider, pactSwiftVersion: "seed")
  try handle.add(
    InteractionPayload(
      description: description,
      request: RequestPayload(method: "GET", path: "/seeded"),
      response: ResponsePayload(status: 200)
    )
  )
  let server = try handle.start(tls: false)
  try RunningServer.writePact(port: server.port, to: directory.path, overwrite: true)
  // Used after the write, so the server is alive during it.
  _ = try server.mismatches()
}

/// The `PactError` that `work` throws. Anything else is a recorded issue.
func thrownPactError<R>(
  _ work: () async throws -> R,
  sourceLocation: SourceLocation = #_sourceLocation
) async -> PactError? {
  do {
    _ = try await work()
    Issue.record("expected a PactError, but nothing was thrown", sourceLocation: sourceLocation)
  } catch let error as PactError {
    return error
  } catch {
    Issue.record("expected a PactError, got \(error)", sourceLocation: sourceLocation)
  }
  return nil
}

func makePact(
  _ directory: URL,
  consumer: String = "web",
  provider: String = "users",
  mode: WriteMode = .merge,
  transport: Transport = .http
) -> Pact {
  Pact(
    consumer: consumer,
    provider: provider,
    writer: PactFileWriter(mode: mode),
    directory: directory,
    transport: transport
  )
}

/// `GET /users/1`, answered with a user.
let getUser =
  Interaction("get a user")
  .given("a user exists")
  .withRequest(method: .get, path: "/users/1")
  .willRespondWith(
    status: 200,
    headers: ["Content-Type": "application/json"],
    body: ["id": .integerLike(1), "name": .like("Mary")]
  )
