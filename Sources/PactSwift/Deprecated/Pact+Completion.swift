public import Foundation

extension Pact {
  /// Runs a test body written in the completion-handler style of PactSwift 1.x.
  ///
  /// `testFunction` is called once, in the caller's isolation, with the mock server's base URL
  /// (`http(s)://127.0.0.1:<port>`, no path) and a `done` function. Call `done` from any thread when the
  /// test has finished its requests. `run` waits for it, without blocking a thread, then verifies the
  /// interactions and writes the pact file, the same as ``run(_:isolation:_:)-(Interaction...,_,_)``.
  ///
  /// This form is deprecated and will be removed in PactSwift 3.0. It stays in every 2.x release.
  ///
  /// Every failure is thrown, never recorded, so this works under XCTest and Swift Testing:
  /// - `done` not called within `timeout` seconds: ``Pact/CompletionTimeout``, whose `seconds` is `timeout`;
  /// - `testFunction` throws: that error, unchanged;
  /// - the task is cancelled while waiting: `CancellationError`;
  /// - in these three cases, when the mock server had received a request that no interaction expects or that did not
  ///   match: ``PactError/verificationFailed(mismatches:bodyError:)``, carrying the error above, as in `run`;
  /// - `timeout` is not finite, or not in `0 < timeout ≤ 86400`: ``PactError/invalidPact(reason:)``, before any
  ///   server starts (1.x accepted any value; a day is the most a test can sensibly wait);
  /// - everything else as in `run`.
  ///
  /// Before `run` returns or throws, the mock server is stopped and removed from the Pact core; the core closes its
  /// port asynchronously, so a request sent right afterwards can still connect briefly.
  ///
  /// The timeout belongs to this form alone: the non-deprecated `run` has none, and a time limit for it comes from
  /// the test framework.
  ///
  /// The timeout counts from when `testFunction` is called, after the mock server is running. Starting the server,
  /// verifying, writing the pact file and stopping the server are not counted.
  ///
  /// Calling `done` more than once, or after the timeout, has no effect.
  ///
  /// Moving from 1.x: make the test method `async throws`, build the interactions as ``Interaction`` values,
  /// replace `mockService.run(timeout: 5) { baseURL, done in ... }` with
  /// `try await pact.run(interaction, timeout: 5) { baseURL, done in ... }`, and remove any
  /// `XCTestExpectation` that only waited for the run. `baseURL` is a `URL` now, so
  /// `URL(string: "\(baseURL)/users")!` becomes `baseURL.appending(path: "users")`. Under Swift Testing, keep
  /// values from a callback thread and check them after `run` returns. If the 1.x body used main-actor state
  /// (UIKit, a `@MainActor` view model), mark the test `@MainActor`: the body then runs on the main actor, as
  /// in a 1.x synchronous test.
  ///
  /// ```swift
  /// let pact = Pact(consumer: "app", provider: "api", writer: PactFileWriter(mode: .merge), directory: pactsDirectory)
  /// try await pact.run(getUsers, timeout: 5) { baseURL, done in
  ///   client.fetchUsers(baseURL: baseURL) { result in
  ///     // assertions
  ///     done()
  ///   }
  /// }
  /// ```
  ///
  /// - Parameters:
  ///   - interactions: the interactions to serve and verify.
  ///   - timeout: seconds to wait for `done`; 10 by default, as in 1.x.
  ///   - testFunction: the test body. It must call `done` when it has finished.
  @available(*, deprecated, message: "Use run(_:isolation:_:) with an async body that takes the MockServer. This completion-handler form will be removed in PactSwift 3.0.")
  public func run(
    _ interactions: Interaction...,
    timeout: TimeInterval = 10,
    isolation: isolated (any Actor)? = #isolation,
    testFunction: (_ baseURL: URL, _ done: @escaping @Sendable () -> Void) throws -> Void
  ) async throws {
    try await completionRun(interactions, timeout: timeout, isolation: isolation, testFunction: testFunction)
  }

  /// The same as the variadic completion-handler `run`, for interactions in an array.
  @available(*, deprecated, message: "Use run(_:isolation:_:) with an async body that takes the MockServer. This completion-handler form will be removed in PactSwift 3.0.")
  public func run(
    _ interactions: [Interaction],
    timeout: TimeInterval = 10,
    isolation: isolated (any Actor)? = #isolation,
    testFunction: (_ baseURL: URL, _ done: @escaping @Sendable () -> Void) throws -> Void
  ) async throws {
    try await completionRun(interactions, timeout: timeout, isolation: isolation, testFunction: testFunction)
  }

  /// The completion run's timer: returns after `duration`, or early when its task is cancelled.
  package static func completionSleep(_ duration: Duration) async {
    _ = try? await Task.sleep(for: duration)
  }

  /// The work of the deprecated completion-handler `run`. It is not deprecated, so the package's tests call it
  /// without a deprecation warning. It goes away with the public overloads.
  ///
  /// `timerSleep` is the timer, ``completionSleep(_:)`` by default. Only the package's tests pass their own, to decide
  /// when the timeout fires.
  package func completionRun(
    _ interactions: [Interaction],
    timeout: TimeInterval = 10,
    isolation: isolated (any Actor)? = #isolation,
    timerSleep: @escaping @Sendable (Duration) async -> Void = { await Pact.completionSleep($0) },
    testFunction: (_ baseURL: URL, _ done: @escaping @Sendable () -> Void) throws -> Void
  ) async throws {
    guard timeout.isFinite, timeout > 0, timeout <= 86_400 else {
      throw PactError.invalidPact(reason: "the timeout must be more than 0 and at most 86400 seconds, got \(timeout)")
    }
    try await run(interactions, isolation: isolation) { server in
      let (signals, continuation) = AsyncStream<CompletionSignal>.makeStream()
      let timer = Task {
        await timerSleep(.seconds(timeout))
        guard !Task.isCancelled else { return }
        continuation.yield(.timedOut)
      }
      defer {
        timer.cancel()
        continuation.finish()  // a later `done` or timer yield is dropped
      }
      try testFunction(server.baseURL) { continuation.yield(.done) }
      var outcome: CompletionSignal?
      for await signal in signals {
        outcome = signal
        break
      }
      switch outcome {
      case .done?: return
      case .timedOut?: throw CompletionTimeout(seconds: timeout)
      case nil: throw CancellationError()  // the stream ends early only when the task is cancelled
      }
    }
  }
}

/// What ended the wait for `done`.
enum CompletionSignal: Sendable { case done, timedOut }

extension Pact {
  /// The deprecated completion-handler `run` waited `seconds` for `done()`, and it was not called. The run throws it
  /// unchanged, or as the `bodyError` of ``PactError/verificationFailed(mismatches:bodyError:)`` when the mock server
  /// had received a wrong request first. It goes away with the completion-handler `run` in PactSwift 3.0.
  public struct CompletionTimeout: Error, Sendable, Hashable, CustomStringConvertible, LocalizedError {
    public let seconds: TimeInterval

    package init(seconds: TimeInterval) {
      self.seconds = seconds
    }

    public var description: String {
      let shown = seconds == seconds.rounded() && seconds.magnitude < 1e9 ? String(Int(seconds)) : String(seconds)
      return "done() was not called within \(shown) seconds; call done() when the test has finished"
    }

    public var errorDescription: String? { description }
  }
}
