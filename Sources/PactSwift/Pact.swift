public import Foundation
internal import PactFFI

/// A consumer, a provider and how to write their pact. `run` serves the
/// interactions from a mock server for the scope of a test body, verifies them, and writes the pact file.
///
/// The library never records a test failure by itself. Every failure is thrown at the test's own `try await`: a
/// ``PactError`` for the pact, or the test body's own error (see ``run(_:body:)-(Interaction...,_)``), so it
/// reports the same way under XCTest and Swift Testing.
public struct Pact: Sendable {
  let consumer: String
  let provider: String
  let writer: PactFileWriter
  let directory: URL
  let transport: Transport

  /// - Parameters:
  ///   - consumer: Not empty, without `/` or NUL: the pact file is `<consumer>-<provider>.json` in `directory`.
  ///   - provider: Not empty, without `/` or NUL: the pact file is `<consumer>-<provider>.json` in `directory`.
  ///   - directory: Where the pact file goes; it is created if missing. There is no default and no
  ///     environment variable (1.x read `PACT_OUTPUT_DIR` and fell back to `~/Documents` or `/tmp/pacts`), so the
  ///     location is always the one the test names. It must be an absolute file URL with no base URL and no host
  ///     (`localhost` aside); for a path under another directory use `base.appending(path:)`. Build it for
  ///     example from `#filePath`. On the iOS simulator, do not use the temporary directory: it does not survive
  ///     to the next test run, and with parallel testing not even to the end of the run. On a physical iOS device
  ///     the directory must be writable by the app, such as the temporary directory, or the write throws
  ///     ``PactError/pactFileWriteFailed(path:code:message:)``.
  ///
  /// `run` checks these and throws ``PactError/invalidPact(reason:)``.
  public init(
    consumer: String,
    provider: String,
    writer: PactFileWriter,
    directory: URL,
    transport: Transport = .http
  ) {
    self.consumer = consumer
    self.provider = provider
    self.writer = writer
    self.directory = directory
    self.transport = transport
  }

  /// Serves `interactions`, runs `body` against the mock server, verifies that exactly the expected requests
  /// arrived, and writes the pact file. Nothing is written when the verification fails or `body` throws.
  ///
  /// `body` runs in the caller's isolation: a `@MainActor` test can touch main-actor state in it, and an actor's method
  /// can touch the actor's state. `run` needs no `isolation:` parameter for that, because PactSwift is built with
  /// `NonisolatedNonsendingByDefault`, so `run` stays on its caller's actor. Calls that start, query, write or stop mock
  /// servers run on an executor of their own, never on the caller's thread or Swift's cooperative thread pool, so many
  /// parallel runs do not hold up other tasks.
  ///
  /// When `body` throws, `run` rethrows that error unchanged, so `XCTSkip`, `XCTUnwrap`, `#require`,
  /// `Test.cancel()`, cancellation and `#expect(throws:)` work in the body as they do outside `run`. One exception:
  /// when the mock server had received a request that no interaction expects, or that did not match, `run` throws
  /// ``PactError/verificationFailed(mismatches:bodyError:)`` with the body's error and every mismatch, because that
  /// request usually caused what the body threw. After such a request an `XCTSkip` or a `Test.cancel()` is
  /// reported as that failure, not as a skip or a cancellation (under xcodebuild, `Test.cancel()` also records
  /// "Test cancelled"). Expected requests that have not arrived yet do not count, so a body
  /// that stops early, for example to skip, gets its own error back. So does a body whose request the core answers
  /// with 500 but records no mismatch for: an unexpected `OPTIONS` request (filtered as a CORS preflight) and a
  /// header value with non-ASCII bytes. Every other failure is a ``PactError``.
  ///
  /// Before `run` returns or throws, the mock server is stopped and removed from the Pact core; the core closes its
  /// port asynchronously, so a request sent right afterwards can still connect briefly.
  ///
  /// The pact file is written on every platform, physical iOS devices included (1.x skipped the write there).
  @discardableResult
  public func run<R>(
    _ interactions: Interaction...,
    body: (MockServer) async throws -> R
  ) async throws -> R {
    try await run(interactions, body: body)
  }

  /// The same as the variadic `run`, for interactions in an array.
  @discardableResult
  public func run<R>(
    _ interactions: [Interaction],
    body: (MockServer) async throws -> R
  ) async throws -> R {
    // 1.–2. Everything before the body. Its failures are PactError.
    let server = try await prepare(interactions)

    // 3.–5. The body, the verdict and the write, while the server is alive.
    let outcome: Result<R, any Error>
    do {
      outcome = .success(try await serve(server, interactions, body))
    } catch {
      outcome = .failure(error)
    }

    // 6. On every path, the core stops the server and forgets it before run returns or throws.
    await server.shutdown()
    return try outcome.get()
  }

  /// Steps 1 and 2 of `run`: the checks that need no server, then the pact in the core and its server.
  private func prepare(_ interactions: [Interaction]) async throws(PactError) -> RunningServer {
    // 1. Everything before a server: the checks, and the encoding, which asks the Pact core for regex examples and
    // checks regex matchers, so an invalid interaction never starts a server.
    guard !consumer.isEmpty else { throw .invalidPact(reason: "the consumer name is empty") }
    guard !provider.isEmpty else { throw .invalidPact(reason: "the provider name is empty") }
    for (role, name) in [("consumer", consumer), ("provider", provider)] {
      // Bytes, not characters: a '/' followed by a combining mark is one Character, and still a path separator.
      if name.utf8.contains(UInt8(ascii: "/")) {
        throw .invalidPact(reason: "the \(role) name contains '/', which would put the pact file in another directory")
      }
      if name.utf8.contains(0) { throw .invalidPact(reason: "the \(role) name contains a NUL character") }
    }
    // A name that is longer than the file system allows would fail late, at the write, after the body.
    if "\(consumer)-\(provider).json".utf8.count > 255 {
      throw .invalidPact(reason: "the pact file name <consumer>-<provider>.json is longer than 255 bytes")
    }
    try Self.checkDirectory(directory)
    guard !interactions.isEmpty else { throw .invalidPact(reason: "run needs at least one interaction") }
    var descriptions: Set<String> = []
    for interaction in interactions {
      guard descriptions.insert(interaction.description).inserted else {
        throw .invalidInteraction(description: interaction.description, reason: "appears twice in this run")
      }
    }
    let examples = ExampleSource.pactCore()
    var payloads: [InteractionPayload] = []
    for interaction in interactions {
      let payload = try interaction.payload(examples: examples)
      payloads.append(payload)
    }
    // The pact file conflicts this process can see, before a server starts. The write checks again.
    try await writer.check(directory: directory, consumer: consumer, provider: provider, interactions: interactions)

    // 2. The pact in the core, and the server, on the core's executor.
    return try await Self.startServer(payloads, consumer: consumer, provider: provider, tls: transport == .https)
  }

  /// Whether the mock server received a request that no interaction expects or that did not match. Every kind but
  /// `missing-request` says so, `.unknown` included.
  package static func sawWrongRequest(_ mismatches: [Mismatch]) -> Bool {
    mismatches.contains { $0.kind != .missingRequest }
  }

  /// Steps 3 to 5 of `run`. It borrows the server, so `run` alone ends it.
  private func serve<R>(
    _ server: borrowing RunningServer,
    _ interactions: [Interaction],
    _ body: (MockServer) async throws -> R
  ) async throws -> R {
    // 3. The body.
    let mock = try mockServer(on: server.port)
    let result: R
    do {
      result = try await body(mock)
    } catch {
      // Owner decision D1 (a′). A request the server received but could not match usually explains what the body
      // threw, so it wins, and the error carries every mismatch. Expected requests that have not arrived do not
      // count: a body that stops early, for example to skip or after cancellation, always leaves some. Any other
      // kind, including one the core adds later (`.unknown`), counts as a wrong request. If the core cannot report
      // its mismatches, the body's error comes back unchanged and that core failure is not reported.
      let seen = ((try? await server.mismatches()) ?? []).map { Mismatch($0) }
      guard Self.sawWrongRequest(seen) else { throw error }
      throw PactError.verificationFailed(mismatches: seen, bodyError: error)
    }

    // 4. The verdict.
    let seen: [MismatchPayload]
    do throws(FFIError) {
      seen = try await server.mismatches()
    } catch {
      throw PactError(mismatchFailure: error)
    }
    let matched = await server.allRequestsMatched  // not inside `||`: its right side cannot await
    if !seen.isEmpty || !matched {
      throw PactError.verificationFailed(mismatches: seen.map { Mismatch($0) }, bodyError: nil)
    }

    // 5. The write, while the server is still alive.
    try await writer.write(
      port: server.port,
      directory: directory,
      consumer: consumer,
      provider: provider,
      interactions: interactions
    )
    return result
  }

  /// The directory must name one absolute place by itself, so that the pact file goes where the test says.
  private static func checkDirectory(_ directory: URL) throws(PactError) {
    guard directory.isFileURL else {
      throw .invalidPact(
        reason: directory.scheme.map { "the directory must be a file URL, got the scheme '\($0)'" }
          ?? "the directory must be a file URL, but it has no scheme"
      )
    }
    // A URL made with `URL(fileURLWithPath:)` for a relative path carries the working directory as its base URL,
    // which cannot be told apart from an absolute base that the test chose.
    guard directory.baseURL == nil else {
      throw .invalidPact(
        reason: "the directory is relative to a base URL ('\(directory.relativePath)'); "
          + "pass an absolute file URL, such as base.appending(path:)"
      )
    }
    if let host = directory.host(percentEncoded: false), !host.isEmpty, host != "localhost" {
      throw .invalidPact(
        reason: "the directory has the host '\(host)'; only file URLs without a host, or with 'localhost', are supported"
      )
    }
    guard directory.path.utf8.first == UInt8(ascii: "/") else {
      throw .invalidPact(reason: "the directory must be an absolute file URL, got the path '\(directory.path)'")
    }
  }

  @PactCoreActor
  private static func startServer(
    _ payloads: [InteractionPayload],
    consumer: String,
    provider: String,
    tls: Bool
  ) throws(PactError) -> RunningServer {
    let handle: PactHandle
    do throws(FFIError) {
      handle = try PactHandle(consumer: consumer, provider: provider, pactSwiftVersion: PactSwiftVersion.current)
    } catch {
      throw PactError(handleFailure: error)
    }
    for payload in payloads {
      do throws(FFIError) {
        try handle.add(payload)
      } catch {
        throw PactError(addFailure: error, description: payload.description)
      }
    }
    do throws(FFIError) {
      return try handle.start(tls: tls)
    } catch {
      throw PactError(startFailure: error)
    }
  }

  private func mockServer(on port: UInt16) throws(PactError) -> MockServer {
    var components = URLComponents()
    components.scheme = transport == .https ? "https" : "http"
    // `MockServer.trustCredential(for:)` trusts exactly this host: change both together.
    components.host = "127.0.0.1"
    components.port = Int(port)
    guard let url = components.url else {
      throw .coreFailure(message: "the mock server URL for port \(port) could not be built")
    }
    return MockServer(baseURL: url, port: port, transport: transport)
  }
}
