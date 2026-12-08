import Foundation
import PactFFI
import PactSwift
import Testing

/// Values sent from any thread, read after the run.
private struct Outbox<Value: Sendable>: Sendable {
  let stream: AsyncStream<Value>
  let continuation: AsyncStream<Value>.Continuation
  init() { (stream, continuation) = AsyncStream.makeStream() }
  func send(_ value: Value) { continuation.yield(value) }
  func collected() async -> [Value] {
    continuation.finish()
    var values: [Value] = []
    for await value in stream { values.append(value) }
    return values
  }
}

/// Sends `GET url` on a URLSession callback thread and passes the status (nil on failure) to `completion` there.
private func getInBackground(_ url: URL, then completion: @escaping @Sendable (_ status: Int?) -> Void) {
  let session = URLSession(configuration: .ephemeral)
  session.dataTask(with: url) { _, response, _ in
    completion((response as? HTTPURLResponse)?.statusCode)
  }.resume()
  session.finishTasksAndInvalidate()
}

private enum InvalidTimeout: CaseIterable {
  case zero, negative, nan, infinity, overADay

  var value: TimeInterval {
    switch self {
    case .zero: 0
    case .negative: -1
    case .nan: .nan
    case .infinity: .infinity
    case .overADay: 86_401
    }
  }
}

private final class CallCounter {
  var value = 0
}

@MainActor private final class MainActorCalls {
  var count = 0
}

/// A caller isolated to an actor. The test function touches the actor's state with no `await`, so it compiles only
/// because it runs on the actor, and `assertIsolated` checks that at run time.
private actor CompletionLedger {
  var calls = 0

  func record(_ pact: Pact, timer: TestTimer) async throws -> Int {
    try await pact.completionRun([getUser], timerSleep: timer.sleep) { baseURL, done in
      self.assertIsolated()
      self.calls += 1
      getInBackground(baseURL.appending(path: "users/1")) { _ in done() }
    }
    return calls
  }
}

private func pactFileExists(in directory: URL) -> Bool {
  FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path)
}

/// The completion run's timer, driven by the test. It records each duration it is asked to sleep for, and returns
/// only when the test calls `fire()` or its task is cancelled.
private struct TestTimer: Sendable {
  private let requests: AsyncStream<Duration>
  private let requestsContinuation: AsyncStream<Duration>.Continuation
  private let fired: AsyncStream<Void>
  private let fireContinuation: AsyncStream<Void>.Continuation

  init() {
    (requests, requestsContinuation) = AsyncStream.makeStream()
    (fired, fireContinuation) = AsyncStream.makeStream()
  }

  /// Pass as `timerSleep:`.
  var sleep: @Sendable (Duration) async -> Void {
    { [self] duration in
      requestsContinuation.yield(duration)
      for await _ in fired {}  // ends on fire(), or when the timer's task is cancelled
    }
  }

  func fire() { fireContinuation.finish() }

  /// The first duration asked for. Call once per timer (AsyncStream has one consumer).
  func firstRequest() async -> Duration? {
    var iterator = requests.makeAsyncIterator()
    return await iterator.next()
  }
}

/// What a raced run reported first.
private enum RunStep: Sendable {
  case timerStarted(Duration?)
  case runEnded((any Error)?)
}

private enum RunEvent: Sendable, Equatable { case fired, ended }

/// Runs `run` and reports how it ended: the error it threw, or nil.
private func finish(_ run: () async throws -> Void) async -> RunStep {
  do {
    try await run()
    return .runEnded(nil)
  } catch {
    return .runEnded(error)
  }
}

@Suite(.timeLimit(.minutes(1))) struct CompletionRunTests {
  @Test func doneFromACallbackThreadPasses() async throws {
    try await withTemporaryDirectory { directory in
      let statuses = Outbox<Int?>()
      try await makePact(directory).completionRun([getUser], timerSleep: TestTimer().sleep) { baseURL, done in
        getInBackground(baseURL.appending(path: "users/1")) { status in
          statuses.send(status)
          done()
        }
      }
      #expect(await statuses.collected() == [200])
      let written = try readPact(at: directory.appending(path: "web-users.json"))
      #expect(written.interactionDescriptions == ["get a user"])
    }
  }

  @Test func doneBeforeReturningWithoutTheRequestFailsVerification() async throws {
    try await withTemporaryDirectory { directory in
      let error = await thrownPactError {
        try await makePact(directory).completionRun([getUser]) { _, done in done() }
      }
      guard case .verificationFailed(let failure)? = error, failure.bodyError == nil else {
        Issue.record("expected verificationFailed, got \(String(describing: error))")
        return
      }
      let mismatches = failure.mismatches
      #expect(!mismatches.isEmpty)
      #expect(!pactFileExists(in: directory))
    }
  }

  @Test func doneTwiceIsHarmless() async throws {
    try await withTemporaryDirectory { directory in
      try await makePact(directory).completionRun([getUser], timerSleep: TestTimer().sleep) { baseURL, done in
        getInBackground(baseURL.appending(path: "users/1")) { _ in
          done()
          done()
          DispatchQueue.global().async { done() }
        }
      }
      #expect(pactFileExists(in: directory))
    }
  }

  @Test func missingDoneTimesOut() async throws {
    try await withTemporaryDirectory { directory in
      let clock = ContinuousClock()
      var reference: Task<Void, Never>?
      var watchTask: Task<CleanupWatch, Never>?
      let start = clock.now
      let error = await thrownError {
        try await makePact(directory).completionRun([getUser], timeout: 0.5) { baseURL, done in
          // The watch is registered through a task on the core's queue. A task that is isolated to an actor is
          // enqueued on its executor when it is created, and the run's own stop job is queued at least 0.5 s later,
          // so the watch exists before the cleanup. If that order were ever broken, the report below would be missing
          // and the test would fail loudly instead of passing by accident.
          guard let port = baseURL.port.flatMap({ UInt16(exactly: $0) }) else {
            Issue.record("the test function was not called with a base URL that has a port")
            return
          }
          watchTask = Task { @PactCoreActor in CleanupWatch.watch(port: port) }
          // A reference at 10 times the timeout, on the same clock. If the run's timer were that slow, this `done()`
          // would win and the run would fail verification instead of timing out.
          reference = Task {
            _ = try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            done()
          }
        }
      }
      let elapsed = clock.now - start
      reference?.cancel()
      guard let timeout = error as? Pact.CompletionTimeout else {
        Issue.record("expected a Pact.CompletionTimeout, got \(String(describing: error))")
        return
      }
      #expect(timeout.seconds == 0.5)
      #expect(timeout.description.contains("done() was not called within"))
      #expect(elapsed >= .seconds(0.5))
      #expect(!pactFileExists(in: directory))

      // The deterministic check: the core stopped the mock server and forgot it before run threw, read in the
      // cleanup's own job so that no other server can have taken the port or the handle yet. The core closes the port
      // asynchronously, so this test does not claim that the port is closed.
      guard let watch = await watchTask?.value else {
        Issue.record("the test function was not called with a port")
        return
      }
      let report = await watch.report
      #expect(
        report?.path == .shutdown,
        "run did not stop its server itself before it threw: \(String(describing: report))"
      )
      #expect(report?.stillRegistered == false, "the core still knew the mock server after its cleanup")
      #expect(report?.handleFreed == true, "the core still knew the pact handle after the cleanup")
    }
  }

  @Test func timeoutMessageNamesTheSeconds() {
    #expect(Pact.CompletionTimeout(seconds: 10).description.contains("done() was not called within 10 seconds"))
    #expect(Pact.CompletionTimeout(seconds: 0.5).description.contains("done() was not called within 0.5 seconds"))
  }

  @Test func lateDoneIsIgnored() async throws {
    try await withTemporaryDirectory { directory in
      let pact = makePact(directory)
      let timer = TestTimer()
      let dones = Outbox<@Sendable () -> Void>()
      await withTaskGroup(of: RunStep.self) { group in
        group.addTask {
          await finish { () async throws in
            try await pact.completionRun([getUser], timeout: 0.2, timerSleep: timer.sleep) { _, done in
              dones.send(done)
            }
          }
        }
        group.addTask {
          let requested = await timer.firstRequest()
          return .timerStarted(requested)
        }
        guard case .timerStarted(_)? = await group.next() else {
          Issue.record("the run ended before it started its timer")
          group.cancelAll()
          return
        }
        timer.fire()
        guard case .runEnded(let error)? = await group.next(), error is Pact.CompletionTimeout else {
          Issue.record("expected the run to end with a Pact.CompletionTimeout")
          return
        }
      }
      // The run has returned, so `done` is late by construction, not because a delay was long enough.
      guard let done = await dones.collected().first else {
        Issue.record("the test function was not called")
        return
      }
      done()
      let late = Outbox<Void>()
      DispatchQueue.global().async {
        done()
        late.send(())
      }
      var signal = late.stream.makeAsyncIterator()
      _ = await signal.next()
      #expect(!pactFileExists(in: directory))
    }
  }

  @Test func throwingTestFunctionErrorIsRethrown() async throws {
    try await withTemporaryDirectory { directory in
      let error = await thrownError {
        try await makePact(directory).completionRun([getUser]) { _, _ in throw URLError(.badURL) }
      }
      #expect((error as? URLError)?.code == .badURL)
      #expect(!pactFileExists(in: directory))
    }
  }

  @Test func mismatchIsVerificationFailed() async throws {
    try await withTemporaryDirectory { directory in
      let error = await thrownPactError {
        try await makePact(directory).completionRun([getUser], timerSleep: TestTimer().sleep) { baseURL, done in
          getInBackground(baseURL.appending(path: "other")) { _ in done() }
        }
      }
      guard case .verificationFailed(let failure)? = error, failure.bodyError == nil else {
        Issue.record("expected verificationFailed, got \(String(describing: error))")
        return
      }
      let mismatches = failure.mismatches
      #expect(!mismatches.isEmpty)
      #expect(!pactFileExists(in: directory))
    }
  }

  @Test func timeoutAfterAWrongRequestIsVerificationFailed() async throws {
    try await withTemporaryDirectory { directory in
      let pact = makePact(directory)
      let timer = TestTimer()
      let answered = Outbox<Int?>()
      let task = Task {
        await thrownError {
          try await pact.completionRun([getUser], timeout: 0.5, timerSleep: timer.sleep) { baseURL, _ in
            getInBackground(baseURL.appending(path: "other")) { status in answered.send(status) }
          }
        }
      }
      // Fire the timeout only after the wrong request has been answered, so the server has seen it.
      var replies = answered.stream.makeAsyncIterator()
      let first = await replies.next()
      #expect(first == 500)
      timer.fire()
      guard case .verificationFailed(let failure)? = await task.value as? PactError else {
        Issue.record("expected verificationFailed")
        return
      }
      let mismatches = failure.mismatches
      let bodyError = failure.bodyError
      #expect((bodyError as? Pact.CompletionTimeout)?.seconds == 0.5)
      #expect(mismatches.contains { $0.kind == .requestNotFound })
      #expect(!pactFileExists(in: directory))
    }
  }

  @Test(arguments: [Pact.Transport.http, .https])
  func baseURLIsSchemeHostAndPort(transport: Pact.Transport) async throws {
    try await withTemporaryDirectory { directory in
      let recorded = Outbox<URL>()
      _ = await thrownPactError {
        try await makePact(directory, transport: transport).completionRun(
          [getUser],
          timerSleep: TestTimer().sleep
        ) { baseURL, done in
          recorded.send(baseURL)
          done()
        }
      }
      let urls = await recorded.collected()
      #expect(urls.count == 1)
      let text = urls.first?.absoluteString ?? ""
      let scheme = transport == .https ? "https" : "http"
      #expect(text.range(of: #"^https?://127\.0\.0\.1:\d+$"#, options: .regularExpression) != nil)
      #expect(text.hasPrefix("\(scheme)://"))
      #expect(urls.first?.path().isEmpty == true)
    }
  }

  @Test(arguments: InvalidTimeout.allCases)
  fileprivate func invalidTimeoutIsRejected(argument: InvalidTimeout) async throws {
    try await withTemporaryDirectory { directory in
      let called = CallCounter()
      let error = await thrownPactError {
        try await makePact(directory).completionRun([getUser], timeout: argument.value) { _, _ in
          called.value += 1
        }
      }
      guard case .invalidPact(let failure)? = error else {
        Issue.record("expected invalidPact, got \(String(describing: error))")
        return
      }
      let reason = failure.reason
      #expect(reason.contains("timeout"))
      #expect(called.value == 0)
    }
  }

  @MainActor @Test func mainActorTestFunctionIsNotBlocked() async throws {
    // No closure in between, as in the plain `run` test: the test function has to run on the main actor.
    let directory = FileManager.default.temporaryDirectory
      .appending(path: "pactswift-\(UUID().uuidString)", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let calls = MainActorCalls()
    try await makePact(directory).completionRun([getUser], timerSleep: TestTimer().sleep) { baseURL, done in
      MainActor.assertIsolated()
      calls.count += 1
      getInBackground(baseURL.appending(path: "users/1")) { _ in
        DispatchQueue.main.async { done() }
      }
    }
    #expect(calls.count == 1)
  }

  @Test func actorTestFunctionRunsOnTheActor() async throws {
    try await withTemporaryDirectory { directory in
      let calls = try await CompletionLedger().record(makePact(directory), timer: TestTimer())
      #expect(calls == 1)
      #expect(pactFileExists(in: directory))
    }
  }

  @Test func nonSendableCapture() async throws {
    try await withTemporaryDirectory { directory in
      let counter = CallCounter()
      try await makePact(directory).completionRun([getUser], timerSleep: TestTimer().sleep) { baseURL, done in
        counter.value += 1
        getInBackground(baseURL.appending(path: "users/1")) { _ in done() }
      }
      #expect(counter.value == 1)
    }
  }

  @Test func cancellationEndsTheWait() async throws {
    try await withTemporaryDirectory { directory in
      let pact = makePact(directory)
      let timer = TestTimer()
      let started = Outbox<Void>()
      let task = Task {
        await thrownError {
          try await pact.completionRun([getUser], timerSleep: timer.sleep) { _, _ in started.send(()) }
        }
      }
      _ = await timer.firstRequest()
      var signals = started.stream.makeAsyncIterator()
      _ = await signals.next()
      task.cancel()
      // A reference for how soon cancellation must end the wait: it fires the test's timer 10 s after the cancel, on
      // the same clock as the run. A run that ends through cancellation has already finished by then and ignores the
      // timer. If cancellation did not end the wait, only this reference would, and the run would throw
      // `Pact.CompletionTimeout` instead of `CancellationError`: the test finishes red after about 10 s on any host,
      // instead of waiting for the suite's limit.
      let reference = Task {
        _ = try? await Task.sleep(for: .seconds(10))
        guard !Task.isCancelled else { return }
        timer.fire()
      }
      defer { reference.cancel() }
      let error = await task.value
      #expect(error is CancellationError, "expected a CancellationError, got \(String(describing: error))")
      #expect(!pactFileExists(in: directory))
    }
  }

  @Test func timeoutFiresWhenTheTimerEnds() async throws {
    try await withTemporaryDirectory { directory in
      let pact = makePact(directory)
      let timer = TestTimer()
      let events = Outbox<RunEvent>()
      await withTaskGroup(of: RunStep.self) { group in
        group.addTask {
          let step = await finish { () async throws in
            try await pact.completionRun([getUser], timeout: 0.5, timerSleep: timer.sleep) { _, _ in }
          }
          events.send(.ended)
          return step
        }
        group.addTask {
          let requested = await timer.firstRequest()
          return .timerStarted(requested)
        }
        guard case .timerStarted(let requested)? = await group.next() else {
          Issue.record("the run ended before it started its timer")
          group.cancelAll()
          return
        }
        #expect(requested == Duration.seconds(0.5))
        // Not a bound: this only gives a hypothetical second timer the chance to end the run first. Load can only
        // weaken the check, never fail it.
        _ = try? await Task.sleep(for: .seconds(1))
        events.send(.fired)
        timer.fire()
        guard case .runEnded(let error)? = await group.next() else {
          Issue.record("expected the run to end")
          return
        }
        #expect((error as? Pact.CompletionTimeout)?.seconds == 0.5)
      }
      #expect(await events.collected() == [.fired, .ended])
      #expect(!pactFileExists(in: directory))
    }
  }

  @Test func defaultTimeoutIsTenSeconds() async throws {
    try await withTemporaryDirectory { directory in
      let pact = makePact(directory)
      let timer = TestTimer()
      let dones = Outbox<@Sendable () -> Void>()
      await withTaskGroup(of: RunStep.self) { group in
        group.addTask {
          await finish { () async throws in
            try await pact.completionRun([getUser], timerSleep: timer.sleep) { baseURL, done in
              getInBackground(baseURL.appending(path: "users/1")) { _ in dones.send(done) }
            }
          }
        }
        group.addTask {
          let requested = await timer.firstRequest()
          return .timerStarted(requested)
        }
        guard case .timerStarted(let requested)? = await group.next() else {
          Issue.record("the run ended before it started its timer")
          group.cancelAll()
          return
        }
        #expect(requested == Duration.seconds(10.0))
        // The run ends only when `done` is called, after the request has been answered. The timer never fires.
        var calls = dones.stream.makeAsyncIterator()
        guard let done = await calls.next() else {
          Issue.record("the request was not answered")
          group.cancelAll()
          return
        }
        done()
        guard case .runEnded(let error)? = await group.next() else {
          Issue.record("the run did not end after done() was called")
          return
        }
        if let error { Issue.record("expected the run to finish, got \(error)") }
      }
    }
  }

  @Test func completionSleepEndsBeforeTenTimesItsDuration() async {
    let clock = ContinuousClock()
    let start = clock.now
    // Both sleeps start together on the same clock, so a stalled host delays both: only a timer of 10 times its
    // duration or more can lose to the reference.
    let first = await withTaskGroup(of: Bool.self, returning: Bool?.self) { group in
      group.addTask {
        await Pact.completionSleep(.seconds(0.5))
        return true
      }
      group.addTask {
        _ = try? await Task.sleep(for: .seconds(5))
        return false
      }
      let winner = await group.next()
      group.cancelAll()
      return winner
    }
    #expect(first == true)
    #expect(clock.now - start >= .seconds(0.5))
  }
}
