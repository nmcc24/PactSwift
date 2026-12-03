import Foundation
import PactSwift
import XCTest

/// The deprecated completion-handler run, called through its public overloads under XCTest: a failure is a
/// thrown error here too. The methods are deprecated themselves, so that calling the deprecated API is not a warning.
final class CompletionRunXCTests: XCTestCase {
  override func setUp() {
    super.setUp()
    // The same as the simulator CI step's default; set here so that Scripts/check-time-limits can check every
    // XCTest class. It applies only when test timeouts are enabled: `swift test` has no such option.
    executionTimeAllowance = 120
  }

  @available(*, deprecated, message: "Exercises the deprecated completion-handler run.")
  func testDoneFromACallbackThread() async throws {
    try await withTemporaryDirectory { directory in
      try await makePact(directory).run(getUser, timeout: 5) { baseURL, done in
        let session = URLSession(configuration: .ephemeral)
        session.dataTask(with: baseURL.appending(path: "users/1")) { _, response, error in
          XCTAssertNil(error)
          XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
          done()
        }.resume()
        session.finishTasksAndInvalidate()
      }
      XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path))
    }
  }

  @available(*, deprecated, message: "Exercises the deprecated completion-handler run.")
  func testMissingDoneThrowsATimeout() async throws {
    try await withTemporaryDirectory { directory in
      var reference: Task<Void, Never>?
      defer { reference?.cancel() }
      do {
        try await makePact(directory).run(
          [getUser],
          timeout: 0.5,
          testFunction: { _, done in
            // A reference at 10 times the timeout, on the same clock. If the run's timer were that slow, this `done()`
            // would win and the run would fail verification instead of timing out.
            reference = Task {
              _ = try? await Task.sleep(for: .seconds(5))
              guard !Task.isCancelled else { return }
              done()
            }
          }
        )
        XCTFail("the run should have thrown")
      } catch let timeout as Pact.CompletionTimeout {
        XCTAssertEqual(timeout.seconds, 0.5)
        XCTAssertTrue(timeout.description.contains("done() was not called within 0.5 seconds"))
      } catch {
        XCTFail("expected a Pact.CompletionTimeout, got \(error)")
      }
      XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path))
    }
  }
}

/// Never called: pins the 1.x-style call shapes of the deprecated run at compile time.
@available(*, deprecated, message: "Exercises the deprecated completion-handler run.")
func completionRunSignaturesCompile(_ pact: Pact) async throws {
  try await pact.run(getUser) { _, done in done() }  // trailing closure, default timeout
  try await pact.run(getUser, timeout: 5) { baseURL, done in
    _ = baseURL.appending(path: "users")
    done()
  }
  try await pact.run([getUser], testFunction: { _, done in done() })  // array, labelled
  try await pact.run(getUser, Interaction("another"), timeout: 1) { _, done in done() }  // variadic before timeout:
  try await pact.run(getUser, getUser, timeout: 1) { _, done in done() }  // two interactions
  try await pact.run(getUser) { _, _ in throw URLError(.badURL) }  // a throwing body
}

/// Never called: the public completion-handler `run` from an actor, whose test function touches the actor's state.
@available(*, deprecated, message: "Exercises the deprecated completion-handler run.")
private actor CompletionCaller {
  var calls = 0

  func runBoth(_ pact: Pact) async throws {
    try await pact.run(getUser, timeout: 1) { _, done in
      calls += 1
      done()
    }
    try await pact.run([getUser], testFunction: { _, done in
      calls += 1
      done()
    })
  }
}

/// Never called: the same from the main actor.
@available(*, deprecated, message: "Exercises the deprecated completion-handler run.")
@MainActor
func completionRunSignaturesCompileOnTheMainActor(_ pact: Pact) async throws {
  try await pact.run(getUser) { _, done in done() }
  try await pact.run([getUser], testFunction: { _, done in done() })
}
