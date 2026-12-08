import Foundation
import PactSwift
import PactSwiftVerifier
import Testing
import XCTest

// A client built with `MainActor` default isolation. It compiles and runs against the public API, as the Swift 6 client of UserClientTests
// does. The compile-only functions at the end are never called.

private let pactDirectory = FileManager.default.temporaryDirectory
  .appending(path: "pactswift-main-actor-\(UUID().uuidString)", directoryHint: .isDirectory)

private let getUser = Interaction("a request for user 1")
  .given("user 1 exists")
  .withRequest(method: .get, path: "/users/1")
  .willRespondWith(status: 200, headers: ["Content-Type": "application/json"], body: ["id": .integerLike(1)])

/// State of the caller that the body of `run` touches, which the module's default isolation makes `@MainActor`.
final class RequestCounter {
  var count = 0
}

/// A delegate of the client's own that trusts the mock server through `MockServer.trustCredential(for:)`.
/// A client module whose default isolation is `MainActor` has to declare its own delegate `nonisolated`, as the
/// documentation of `MockServer.trustCredential(for:)` says.
nonisolated final class OwnTrustDelegate: NSObject, URLSessionDelegate, Sendable {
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

@Suite(.timeLimit(.minutes(1)))
struct MainActorClientSuite {
  @Test func runsAPactWithABodyThatTouchesCallerState() async throws {
    let counter = RequestCounter()
    let pact = Pact(consumer: "client", provider: "users", directory: pactDirectory)

    try await pact.run(getUser) { server in
      let session = URLSession(configuration: .ephemeral)
      defer { session.finishTasksAndInvalidate() }
      let (_, response) = try await session.data(from: server.baseURL.appending(path: "users/1"))
      #expect((response as? HTTPURLResponse)?.statusCode == 200)
      counter.count += 1
    }
    #expect(counter.count == 1)
  }

  @Test func runsOverHTTPSWithTheLibrarysDelegate() async throws {
    let pact = Pact(consumer: "client", provider: "users", directory: pactDirectory, transport: .https)

    try await pact.run(getUser) { server in
      let session = URLSession(
        configuration: .ephemeral,
        delegate: MockServer.TrustDelegate(server: server),
        delegateQueue: nil
      )
      defer { session.finishTasksAndInvalidate() }
      let (_, response) = try await session.data(from: server.baseURL.appending(path: "users/1"))
      #expect((response as? HTTPURLResponse)?.statusCode == 200)
    }
  }

  @Test func runsOverHTTPSWithTheClientsOwnDelegate() async throws {
    let pact = Pact(consumer: "client", provider: "users", directory: pactDirectory, transport: .https)

    try await pact.run(getUser) { server in
      let session = URLSession(
        configuration: .ephemeral,
        delegate: OwnTrustDelegate(server: server),
        delegateQueue: nil
      )
      defer { session.finishTasksAndInvalidate() }
      let (_, response) = try await session.data(from: server.baseURL.appending(path: "users/1"))
      #expect((response as? HTTPURLResponse)?.statusCode == 200)
    }
  }

  @Test func aVerificationOfAnEmptyDirectoryFails() async throws {
    let empty = FileManager.default.temporaryDirectory
      .appending(path: "pactswift-main-actor-empty-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: empty) }
    // No provider is needed: the core finds no pact, so it verifies nothing.
    let options = ProviderVerifier.Options(
      provider: .init(name: "users", port: 1), pactsSource: .directories([empty]))

    do {
      _ = try await ProviderVerifier().verify(options: options)
      Issue.record("a verification of an empty directory should fail")
    } catch let error as ProviderVerifier.VerificationError {
      guard case .verificationFailed(let report) = error else {
        Issue.record("unexpected error \(error)")
        return
      }
      #expect(report.interactions.isEmpty)
    } catch {
      Issue.record("unexpected error \(error)")
    }
  }
}

/// The deprecated completion-handler run.
///
/// Under `MainActor` default isolation an `XCTestCase` subclass must be `nonisolated`: its inherited initializers are
/// nonisolated, and a main-actor class cannot override them. Test methods that use main-actor state say `@MainActor`.
nonisolated final class MainActorClientXCTests: XCTestCase {
  override func setUp() {
    super.setUp()
    executionTimeAllowance = 60
  }

  @available(*, deprecated, message: "Shows the deprecated completion-handler run.")
  @MainActor
  func testRunWithACompletionHandler() async throws {
    let pact = Pact(consumer: "client", provider: "users", directory: pactDirectory)

    try await pact.run(getUser, timeout: 5) { baseURL, done in
      let session = URLSession(configuration: .ephemeral)
      session.dataTask(with: baseURL.appending(path: "users/1")) { _, response, error in
        XCTAssertNil(error)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        done()
      }.resume()
      session.finishTasksAndInvalidate()
    }
  }
}

// MARK: - Compile-only

func mainActorDescribePactError(_ error: PactError) -> String {
  switch error {
  case .invalidPact(let failure): "invalidPact: \(failure.reason)"
  case .invalidInteraction(let failure): "invalidInteraction \(failure.interactionDescription): \(failure.reason)"
  case .serverStartFailed(let failure): "serverStartFailed \(failure.code): \(failure.message)"
  case .verificationFailed(let failure):
    "verificationFailed: \(failure.mismatches.count) mismatches, body error \(failure.bodyError.map { "\($0)" } ?? "none")"
  case .pactFileWriteFailed(let failure):
    "pactFileWriteFailed \(failure.path) \(String(describing: failure.code)): \(failure.message)"
  case .coreFailure(let failure): "coreFailure: \(failure.message)"
  @unknown default: "a PactError this client does not know"
  }
}

func mainActorDescribeVerificationError(_ error: ProviderVerifier.VerificationError) -> String {
  switch error {
  case .invalidOptions(let failure): "invalidOptions: \(failure.reason)"
  case .verificationFailed(let report): "verificationFailed: \(report.interactions.count) interactions"
  case .coreFailure(let failure): "coreFailure \(failure.code.map { "\($0)" } ?? "none"): \(failure.message)"
  @unknown default: "a VerificationError this client does not know"
  }
}

func mainActorCodeOfAPortFailure(_ run: () async throws -> Void) async -> Int32? {
  do {
    try await run()
    return nil
  } catch PactError.serverStartFailed(let failure) where failure.code == -3 {
    return failure.code
  } catch {
    return nil
  }
}

func mainActorOptionsThatAllowPlugins() -> ProviderVerifier.Options {
  ProviderVerifier.Options(provider: .init(name: "P", port: 8080), pactsSource: .files([]), allowPlugins: true)
}
