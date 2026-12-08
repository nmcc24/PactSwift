public import Foundation
import PactFFI

/// A consumer, a provider, and the directory of their pact file. `run` serves the
/// interactions from a mock server for the scope of a test body, verifies them, and writes the pact file.
///
/// The library never records a test failure by itself. Every failure is thrown at the test's own `try await`: a
/// ``PactError`` for the pact, or the test body's own error (see ``run(_:body:)-(Interaction...,_)``), so it
/// reports the same way under XCTest and Swift Testing.
///
/// ## The pact file
///
/// Every run merges its interactions into `<consumer>-<provider>.json` in `directory`. The Pact core merges by
/// description and provider-state names (a newer interaction without provider states matches any older interaction
/// with its description; see below), and the newer interaction replaces the older one without a conflict (V4 merge).
/// The other interactions on disk stay.
///
/// Within one process, `Pact.run` throws ``PactError/invalidInteraction(_:)`` when a different
/// interaction reuses the description and provider-state names that an earlier run wrote to the same file. The
/// same description with other provider-state names is a separate interaction, and the file keeps both. An
/// interaction without provider states cannot share its description with one that has provider states: the
/// core's merge treats an interaction without provider states as the same as any interaction with its
/// description, so one of them would be lost depending on test order. `run` throws
/// ``PactError/invalidInteraction(_:)`` for it in either order. It does so before it starts a mock
/// server, except when the pact directory was deleted since the earlier write or two runs overlap: those throw when
/// the write runs, after the test body.
/// Examples count too: an interaction built with an example made per call, such as `.like(UUID().uuidString)`,
/// differs on every call, so use a generator (`randomUUID()`) or a fixed example there. Across processes nothing
/// detects a reuse.
///
/// The pact file is `<consumer>-<provider>.json`, so within one process `run` throws
/// ``PactError/invalidPact(_:)`` when two different pairs of names give the same file name in the same
/// directory (`a-b` with `c`, and `a` with `b-c`). Case is ignored on every volume, because the default macOS and
/// iOS volumes ignore it, so `Web` and `web` collide, and a case-sensitive volume gets a false positive. The
/// comparison lower-cases the file name; it is not full case folding, so a pair that a volume folds together
/// anyway (`ſ` and `s`) is not caught. As for the conflicts above, `run` normally throws before it starts a mock
/// server, and at the write, after the test body, when the pact directory was deleted or two runs overlap. Across
/// processes nothing detects a collision.
///
/// A pact file written by several processes that reuse a description, or reordered by hand or by another tool, with
/// several variants of one description (some with and some without provider states, or with different provider
/// states), can make the Pact core panic while it sorts the interactions to merge. The process's later mock servers
/// then fail to start. Delete such a file before the test run.
///
/// Several test processes can write one pact file at once: the Pact core (0.5.14, `pact_models` 1.3.17 or later)
/// holds the file lock from the read through the merged write, so no write is lost to a concurrent one. A
/// description reused across processes is still replaced silently, as above: `swift test --parallel` runs every
/// XCTest test in a process of its own, so the checks above do not fire between XCTest tests, and descriptions must be
/// unique.
/// `swift test` runs XCTest and Swift Testing in separate processes, and parallel testing (`swift test --parallel`,
/// or Xcode's) adds more. Because every run merges, an interaction that a test renames or removes stays in the file
/// until the pact directory is deleted. Delete it before the test run, in a scheme pre-action or a CI step, never from
/// a test: a test cannot tell whether another process of the same run has already written. On the iOS simulator, do
/// not use the temporary directory, which does not survive to the next run: a directory built from `#filePath` keeps
/// the file.
public struct Pact: Sendable {
  let consumer: String
  let provider: String
  let writer = PactFileWriter()
  let directory: URL
  let transport: Transport

  /// - Parameters:
  ///   - consumer: Not empty, without `/` or NUL: the pact file is `<consumer>-<provider>.json` in `directory`.
  ///   - provider: Not empty, without `/` or NUL: the pact file is `<consumer>-<provider>.json` in `directory`.
  ///   - directory: Where the pact file goes; it is created if missing. There is no default and no
  ///     environment variable (1.x read `PACT_OUTPUT_DIR` and fell back to `~/Documents` or `/tmp/pacts`), so the
  ///     location is always the one the test names. It must be an absolute file URL with no base URL, no host
  ///     (`localhost` aside), no user information or port, no query or fragment, and no encoded `/` or NUL in its
  ///     path (`URL(filePath:)` makes such a URL for a name with `?` or `#`); for a path under another directory use `base.appending(path:)`. Build it for
  ///     example from `#filePath`. On the iOS simulator, do not use the temporary directory: it does not survive
  ///     to the next test run, and with parallel testing not even to the end of the run. On a physical iOS device
  ///     the directory must be writable by the app, such as the temporary directory, or the write throws
  ///     ``PactError/pactFileWriteFailed(_:)``.
  ///   - transport: ``Transport/http`` (the default) or ``Transport/https`` for the mock server.
  ///
  /// `run` checks these and throws ``PactError/invalidPact(_:)``.
  public init(
    consumer: String,
    provider: String,
    directory: URL,
    transport: Transport = .http
  ) {
    self.consumer = consumer
    self.provider = provider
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
  /// ``PactError/verificationFailed(_:)`` with the body's error and every mismatch, because that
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
    guard !consumer.isEmpty else { throw .invalidPact(.init(reason: "the consumer name is empty")) }
    guard !provider.isEmpty else { throw .invalidPact(.init(reason: "the provider name is empty")) }
    for (role, name) in [("consumer", consumer), ("provider", provider)] {
      // Bytes, not characters: a '/' followed by a combining mark is one Character, and still a path separator.
      if name.utf8.contains(UInt8(ascii: "/")) {
        throw .invalidPact(
          .init(reason: "the \(role) name contains '/', which would put the pact file in another directory"))
      }
      if name.utf8.contains(0) { throw .invalidPact(.init(reason: "the \(role) name contains a NUL character")) }
    }
    // A name that is longer than the file system allows would fail late, at the write, after the body.
    if "\(consumer)-\(provider).json".utf8.count > 255 {
      throw .invalidPact(.init(reason: "the pact file name <consumer>-<provider>.json is longer than 255 bytes"))
    }
    try Self.checkDirectory(directory)
    guard !interactions.isEmpty else { throw .invalidPact(.init(reason: "run needs at least one interaction")) }
    var descriptions: Set<String> = []
    for interaction in interactions {
      guard descriptions.insert(interaction.description).inserted else {
        throw .invalidInteraction(
          .init(interactionDescription: interaction.description, reason: "appears twice in this run"))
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
  package static func sawWrongRequest(_ mismatches: [PactError.Mismatch]) -> Bool {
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
      // A request the server received but could not match usually explains what the body
      // threw, so it wins, and the error carries every mismatch. Expected requests that have not arrived do not
      // count: a body that stops early, for example to skip or after cancellation, always leaves some. Any other
      // kind, including one the core adds later (`.unknown`), counts as a wrong request. If the core cannot report
      // its mismatches, the body's error comes back unchanged and that core failure is not reported.
      let seen = ((try? await server.mismatches()) ?? []).map { PactError.Mismatch($0) }
      guard Self.sawWrongRequest(seen) else { throw error }
      throw PactError.verificationFailed(.init(mismatches: seen, bodyError: error))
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
      throw PactError.verificationFailed(.init(mismatches: seen.map { PactError.Mismatch($0) }, bodyError: nil))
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
  ///
  /// `ProviderVerifier.Options.validateFileURLs` (PactSwiftVerifier) applies the same rules, in the same order, to the
  /// file URLs of a pacts source. Change the two together. No message prints the URL or its path, which can hold
  /// credentials.
  private static func checkDirectory(_ directory: URL) throws(PactError) {
    guard directory.isFileURL else {
      throw .invalidPact(.init(
        reason: directory.scheme == nil
          ? "the directory must be a file URL, but it has no scheme"
          : "the directory must be a file URL, but it has another scheme"
      ))
    }
    // A URL made with `URL(fileURLWithPath:)` for a relative path carries the working directory as its base URL,
    // which cannot be told apart from an absolute base that the test chose.
    guard directory.baseURL == nil else {
      throw .invalidPact(.init(
        reason: "the directory is relative to a base URL; pass an absolute file URL, such as base.appending(path:)"
      ))
    }
    if let host = directory.host(percentEncoded: false), !host.isEmpty, host != "localhost" {
      throw .invalidPact(.init(
        reason: "the directory has a host other than 'localhost', which is not supported"
      ))
    }
    // The path is all that is used, so user information, a port, a query or a fragment would be dropped without a word.
    if directory.user(percentEncoded: true) != nil || directory.password(percentEncoded: true) != nil
      || directory.port != nil
    {
      throw .invalidPact(.init(reason: "the directory has user information or a port, which are not supported"))
    }
    if directory.query(percentEncoded: true) != nil || directory.fragment(percentEncoded: true) != nil {
      throw .invalidPact(.init(
        reason: "the directory has a query or fragment, which the path does not include; "
          + "build the URL with URL(filePath:) so that '?' and '#' belong to the path"
      ))
    }
    guard directory.path.utf8.first == UInt8(ascii: "/") else {
      // Not the path: for `file:user:secret@host/p` it is the whole authority, with its credentials.
      throw .invalidPact(.init(reason: "the directory must be an absolute file URL, but its path is relative"))
    }
    // The path is decoded: `%2F` would name another directory than the URL spells, and `%00` cannot be used.
    let encoded = directory.path(percentEncoded: true).uppercased()
    if encoded.contains("%2F") || encoded.contains("%00") {
      throw .invalidPact(.init(
        reason: "the directory has an encoded '/' or NUL in its path, which cannot be used as the URL spells it"
      ))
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
      throw .coreFailure(.init(message: "the mock server URL for port \(port) could not be built"))
    }
    return MockServer(baseURL: url, port: port, transport: transport)
  }
}

extension Pact {
  /// How the mock server speaks.
  ///
  /// This enum may gain cases in a 2.x release: a `switch` over it outside PactSwift needs `@unknown default`.
  @nonexhaustive
  public enum Transport: Sendable, Hashable {
    case http
    /// TLS, with a self-signed certificate that the Pact core makes for each mock server. The certificate names
    /// `localhost` only, and no certificate authority signs it, so no client trusts it by default. Trust it with
    /// ``MockServer/trustCredential(for:)`` in your `URLSessionDelegate`, or with ``MockServer/TrustDelegate``.
    case https
  }
}
