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
private func getInBackground(
  _ url: URL,
  timeout: TimeInterval? = nil,
  then completion: @escaping @Sendable (_ status: Int?) -> Void
) {
  let configuration = URLSessionConfiguration.ephemeral
  if let timeout {
    configuration.timeoutIntervalForRequest = timeout
    configuration.timeoutIntervalForResource = timeout
  }
  let session = URLSession(configuration: configuration)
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

private func pactFileExists(in directory: URL) -> Bool {
  FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path)
}

@Suite(.timeLimit(.minutes(1))) struct CompletionRunTests {
  @Test func doneFromACallbackThreadPasses() async throws {
    try await withTemporaryDirectory { directory in
      let statuses = Outbox<Int?>()
      try await makePact(directory).completionRun([getUser]) { baseURL, done in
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
      guard case .verificationFailed(let mismatches)? = error else {
        Issue.record("expected verificationFailed, got \(String(describing: error))")
        return
      }
      #expect(!mismatches.isEmpty)
      #expect(!pactFileExists(in: directory))
    }
  }

  @Test func doneTwiceIsHarmless() async throws {
    try await withTemporaryDirectory { directory in
      try await makePact(directory).completionRun([getUser]) { baseURL, done in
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
      let recorded = Outbox<URL>()
      let start = clock.now
      let error = await thrownPactError {
        try await makePact(directory).completionRun([getUser], timeout: 0.5) { baseURL, _ in
          recorded.send(baseURL)
        }
      }
      let elapsed = clock.now - start
      guard case .body(let inner, _)? = error, let timeout = inner as? CompletionTimeout else {
        Issue.record("expected a body error holding a CompletionTimeout, got \(String(describing: error))")
        return
      }
      #expect(timeout.seconds == 0.5, "the timeout error did not carry the 0.5 s timeout: \(timeout.seconds)")
      #expect(
        timeout.description.contains("done() was not called within"),
        "the timeout description did not say done() was not called: \(timeout.description)")
      #expect(elapsed < .seconds(5), "the run took \(elapsed), over the 5 s bound")
      #expect(!pactFileExists(in: directory), "a pact file was written although the run timed out")

      // The deterministic check: the core stopped the mock server and forgot it before run threw. The core closes
      // the port asynchronously, so the request below may still connect. It asks for a path no interaction serves:
      // it shows only that a late request neither hangs the test nor gets a 200, not whether the server answered.
      let urls = await recorded.collected()
      guard let baseURL = urls.first, let port = baseURL.port.flatMap({ UInt16(exactly: $0) }) else {
        Issue.record("the test function was not called with a base URL that has a port")
        return
      }
      let registered = await RunningServer.isRegistered(port: port)
      #expect(!registered, "the core still knows the mock server after the run")

      let afterwards = Outbox<Int?>()
      getInBackground(baseURL.appending(path: "not-an-interaction"), timeout: 5) { afterwards.send($0) }
      var statuses = afterwards.stream.makeAsyncIterator()
      let status = await statuses.next() ?? nil
      #expect(status != 200, "a request after the run was answered with 200")
    }
  }

  @Test func timeoutMessageNamesTheSeconds() {
    #expect(CompletionTimeout(seconds: 10).description.contains("done() was not called within 10 seconds"))
    #expect(CompletionTimeout(seconds: 0.5).description.contains("done() was not called within 0.5 seconds"))
  }

  @Test func lateDoneIsIgnored() async throws {
    try await withTemporaryDirectory { directory in
      let late = Outbox<Void>()
      let error = await thrownPactError {
        try await makePact(directory).completionRun([getUser], timeout: 0.2) { _, done in
          DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
            done()
            late.send(())
          }
        }
      }
      guard case .body(let inner, _)? = error else {
        Issue.record("expected a body error, got \(String(describing: error))")
        return
      }
      #expect(inner is CompletionTimeout)
      var iterator = late.stream.makeAsyncIterator()
      _ = await iterator.next()
    }
  }

  @Test func throwingTestFunctionIsABodyError() async throws {
    try await withTemporaryDirectory { directory in
      let error = await thrownPactError {
        try await makePact(directory).completionRun([getUser]) { _, _ in throw URLError(.badURL) }
      }
      guard case .body(let inner, _)? = error else {
        Issue.record("expected a body error, got \(String(describing: error))")
        return
      }
      #expect((inner as? URLError)?.code == .badURL)
      #expect(!pactFileExists(in: directory))
    }
  }

  @Test func mismatchIsVerificationFailed() async throws {
    try await withTemporaryDirectory { directory in
      let error = await thrownPactError {
        try await makePact(directory).completionRun([getUser]) { baseURL, done in
          getInBackground(baseURL.appending(path: "other")) { _ in done() }
        }
      }
      guard case .verificationFailed(let mismatches)? = error else {
        Issue.record("expected verificationFailed, got \(String(describing: error))")
        return
      }
      #expect(!mismatches.isEmpty)
      #expect(!pactFileExists(in: directory))
    }
  }

  @Test(arguments: [Transport.http, .https])
  func baseURLIsSchemeHostAndPort(transport: Transport) async throws {
    try await withTemporaryDirectory { directory in
      let recorded = Outbox<URL>()
      _ = await thrownPactError {
        try await makePact(directory, transport: transport).completionRun([getUser]) { baseURL, done in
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
      guard case .invalidPact(let reason)? = error else {
        Issue.record("expected invalidPact, got \(String(describing: error))")
        return
      }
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
    try await makePact(directory).completionRun([getUser]) { baseURL, done in
      MainActor.assertIsolated()
      calls.count += 1
      getInBackground(baseURL.appending(path: "users/1")) { _ in
        DispatchQueue.main.async { done() }
      }
    }
    #expect(calls.count == 1)
  }

  @Test func nonSendableCapture() async throws {
    try await withTemporaryDirectory { directory in
      let counter = CallCounter()
      try await makePact(directory).completionRun([getUser]) { baseURL, done in
        counter.value += 1
        getInBackground(baseURL.appending(path: "users/1")) { _ in done() }
      }
      #expect(counter.value == 1)
    }
  }

  @Test func cancellationEndsTheWait() async throws {
    try await withTemporaryDirectory { directory in
      let pact = makePact(directory)
      let clock = ContinuousClock()
      let start = clock.now
      let task = Task {
        await thrownPactError { try await pact.completionRun([getUser], timeout: 60) { _, _ in } }
      }
      try await Task.sleep(for: .milliseconds(200))
      task.cancel()
      let error = await task.value
      guard case .body(let inner, _)? = error else {
        Issue.record("expected a body error, got \(String(describing: error))")
        return
      }
      #expect(inner is CancellationError)
      #expect(clock.now - start < .seconds(10))
      #expect(!pactFileExists(in: directory))
    }
  }
}
