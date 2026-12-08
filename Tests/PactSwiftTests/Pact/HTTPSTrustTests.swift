import Foundation
import PactSwift
import Testing

/// Every negative test sends its untrusted request BEFORE the trusted `call`, and the order must stay. The core's TLS
/// server resumes TLS sessions, and Apple's TLS session cache can be shared by sessions of one process. Once a
/// trusted handshake to `127.0.0.1:<port>` has succeeded, a later connection to the same server may resume that
/// session and skip the trust challenge, so an "untrusted" request sent after it could get a 200.
@Suite("HTTPS trust", .timeLimit(.minutes(2)))
struct HTTPSTrustTests {
  @Test func aDelegateThatForwardsToTheCheckReachesTheServer() async throws {
    try await withTemporaryDirectory { directory in
      try await makePact(directory, transport: .https).run(getUser) { server in
        let code = try await status(of: usersURL(server), delegate: ForwardingDelegate(server: server))
        #expect(code == 200)
      }
    }
  }

  @Test func theReadyMadeDelegateReachesTheServer() async throws {
    try await withTemporaryDirectory { directory in
      try await makePact(directory, transport: .https).run(getUser) { server in
        let code = try await status(of: usersURL(server), delegate: MockServer.TrustDelegate(server: server))
        #expect(code == 200)
      }
    }
  }

  @Test func withoutTheCheckTheServerIsNotTrusted() async throws {
    try await withTemporaryDirectory { directory in
      try await makePact(directory, transport: .https).run(getUser) { server in
        let error = await failure(of: usersURL(server), delegate: nil)
        #expect(error?.code == .serverCertificateUntrusted)
        let reply = try await call(server, "/users/1")
        #expect(reply.status == 200)
      }
    }
  }

  @Test func anotherPortIsNotTrusted() async throws {
    try await withTemporaryDirectory { directory in
      try await makePact(directory, transport: .https).run(getUser) { server in
        let otherPort = server.port == .max ? server.port - 1 : server.port + 1
        let other = MockServer(baseURL: server.baseURL, port: otherPort, transport: .https)
        let log = ChallengeLog()
        let error = await failure(of: usersURL(server), delegate: RecordingDelegate(server: other, log: log))
        #expect(error?.code == .serverCertificateUntrusted)
        await expectDeclined(log, host: "127.0.0.1", port: Int(server.port))
        let reply = try await call(server, "/users/1")
        #expect(reply.status == 200)
      }
    }
  }

  @Test func theReadyMadeDelegateDoesNotTrustAnotherPort() async throws {
    try await withTemporaryDirectory { directory in
      try await makePact(directory, transport: .https).run(getUser) { server in
        let otherPort = server.port == .max ? server.port - 1 : server.port + 1
        let other = MockServer(baseURL: server.baseURL, port: otherPort, transport: .https)
        let error = await failure(of: usersURL(server), delegate: MockServer.TrustDelegate(server: other))
        #expect(error?.code == .serverCertificateUntrusted)
        let reply = try await call(server, "/users/1")
        #expect(reply.status == 200)
      }
    }
  }

  @Test func theReadyMadeDelegateTrustsNothingForAnHTTPServerValue() async throws {
    try await withTemporaryDirectory { directory in
      try await makePact(directory, transport: .https).run(getUser) { server in
        let plain = MockServer(baseURL: server.baseURL, port: server.port, transport: .http)
        let error = await failure(of: usersURL(server), delegate: MockServer.TrustDelegate(server: plain))
        #expect(error?.code == .serverCertificateUntrusted)
        let reply = try await call(server, "/users/1")
        #expect(reply.status == 200)
      }
    }
  }

  @Test func anotherHostIsNotTrusted() async throws {
    try await withTemporaryDirectory { directory in
      try await makePact(directory, transport: .https).run(getUser) { server in
        guard var components = URLComponents(url: usersURL(server), resolvingAgainstBaseURL: false) else {
          throw URLError(.badURL)
        }
        components.host = "localhost"
        guard let url = components.url else { throw URLError(.badURL) }
        // Independent of the URLError code, which depends on the platform's resolver: the check was consulted for
        // host `localhost`, it declined, and the request failed.
        let log = ChallengeLog()
        let error = await failure(of: url, delegate: RecordingDelegate(server: server, log: log))
        #expect(error != nil)
        await expectDeclined(log, host: "localhost", port: Int(server.port))
        let reply = try await call(server, "/users/1")
        #expect(reply.status == 200)
      }
    }
  }

  @Test func anHTTPServerValueTrustsNothing() async throws {
    try await withTemporaryDirectory { directory in
      try await makePact(directory, transport: .https).run(getUser) { server in
        let plain = MockServer(baseURL: server.baseURL, port: server.port, transport: .http)
        let log = ChallengeLog()
        let error = await failure(of: usersURL(server), delegate: RecordingDelegate(server: plain, log: log))
        #expect(error?.code == .serverCertificateUntrusted)
        await expectDeclined(log, host: "127.0.0.1", port: Int(server.port))
        let reply = try await call(server, "/users/1")
        #expect(reply.status == 200)
      }
    }
  }
}

/// A delegate that only forwards to the public check, as a client's own delegate would.
private final class ForwardingDelegate: NSObject, URLSessionDelegate, Sendable {
  let server: MockServer

  init(server: MockServer) {
    self.server = server
  }

  func urlSession(
    _ session: URLSession,
    didReceive challenge: URLAuthenticationChallenge
  ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
    if let credential = server.trustCredential(for: challenge) { return (.useCredential, credential) }
    return (.performDefaultHandling, nil)
  }
}

/// The server-trust challenges a delegate saw, and whether the check declined each.
private actor ChallengeLog {
  struct Entry: Sendable, Hashable {
    var host: String
    var port: Int
    var declined: Bool
  }

  private(set) var entries: [Entry] = []

  func record(host: String, port: Int, declined: Bool) {
    entries.append(Entry(host: host, port: port, declined: declined))
  }
}

/// Forwards to the check like `ForwardingDelegate` and records what it decided. The state lives in an actor, so the
/// async delegate method never blocks a thread.
private final class RecordingDelegate: NSObject, URLSessionDelegate, Sendable {
  let server: MockServer
  let log: ChallengeLog

  init(server: MockServer, log: ChallengeLog) {
    self.server = server
    self.log = log
  }

  func urlSession(
    _ session: URLSession,
    didReceive challenge: URLAuthenticationChallenge
  ) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
    let space = challenge.protectionSpace
    let credential = server.trustCredential(for: challenge)
    if space.authenticationMethod == NSURLAuthenticationMethodServerTrust {
      await log.record(host: space.host, port: space.port, declined: credential == nil)
    }
    if let credential { return (.useCredential, credential) }
    return (.performDefaultHandling, nil)
  }
}

private func usersURL(_ server: MockServer) -> URL {
  server.baseURL.appending(path: "users/1")
}

private func status(of url: URL, delegate: (any URLSessionDelegate)?) async throws -> Int {
  let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
  defer { session.finishTasksAndInvalidate() }
  let (_, response) = try await session.data(from: url)
  guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
  return http.statusCode
}

/// The `URLError` the request throws. Records an issue and returns nil if it succeeds or throws something else.
private func failure(
  of url: URL,
  delegate: (any URLSessionDelegate)?,
  sourceLocation: SourceLocation = #_sourceLocation
) async -> URLError? {
  let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
  defer { session.finishTasksAndInvalidate() }
  do {
    _ = try await session.data(from: url)
    Issue.record("the request to \(url) succeeded, but it should have failed", sourceLocation: sourceLocation)
  } catch let error as URLError {
    return error
  } catch {
    Issue.record("the request to \(url) threw \(error), not a URLError", sourceLocation: sourceLocation)
  }
  return nil
}

/// The check was consulted for `host` and `port`, and it declined every such challenge.
private func expectDeclined(
  _ log: ChallengeLog,
  host: String,
  port: Int,
  sourceLocation: SourceLocation = #_sourceLocation
) async {
  let matching = await log.entries.filter { $0.host == host && $0.port == port }
  #expect(!matching.isEmpty, "no server-trust challenge for \(host):\(port)", sourceLocation: sourceLocation)
  let allDeclined = matching.allSatisfy { $0.declined }
  #expect(allDeclined, "the check accepted \(host):\(port)", sourceLocation: sourceLocation)
}
