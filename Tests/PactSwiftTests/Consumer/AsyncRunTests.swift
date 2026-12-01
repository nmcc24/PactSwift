import Foundation
import PactSwift
import Testing

private let consumerName = "pactswift-unit-tests"
private let providerName = "unit-test-api-provider"

private func asyncPact(_ directory: URL) -> Pact {
  makePact(directory, consumer: consumerName, provider: providerName, mode: .merge)
}

private func fileWasWritten(in directory: URL) -> Bool {
  pactFileExists(in: directory, consumer: consumerName, provider: providerName)
}

private let elements = Interaction("Request for a list")
  .given("elements exist")
  .withRequest(method: .get, path: "/elements")
  .willRespondWith(status: 200)

private struct TestError: LocalizedError {
  var failureReason: String? { "Test Failure" }
}

@Suite("AsyncMockService") struct AsyncRunTests {
  @Test("testMockService_SimpleGetRequest_InsideTask") func requestFromAnUnstructuredTask() async throws {
    try await withTemporaryDirectory { directory in
      let status = try await asyncPact(directory).run(elements) { server in
        try await Task { try await call(server, "/elements").status }.value
      }
      #expect(status == 200)
      #expect(fileWasWritten(in: directory))
    }
  }

  @Test("testMockService_SimpleGetRequest_RunAsync") func asyncBody() async throws {
    try await withTemporaryDirectory { directory in
      let status = try await asyncPact(directory).run(elements) { server in
        try await call(server, "/elements").status
      }
      #expect(status == 200)
    }
  }

  // 1.x had `run(timeout:)`, and this test let it time out. 2.0 has no timeout parameter: a body that is cancelled
  // throws, and a test framework limit ends a body that hangs.
  @Test(
    "testMockService_SimpleGetRequest_RunAsyncTimesOut",
    .timeLimit(.minutes(1))
  ) func cancelledBodyThrowsAndWritesNothing() async throws {
    try await withTemporaryDirectory { directory in
      let pact = asyncPact(directory)
      let (signal, continuation) = AsyncStream<Void>.makeStream()
      let task = Task {
        defer { continuation.finish() }
        try await pact.run(elements) { server in
          _ = try await call(server, "/elements")
          continuation.yield()
          // Longer than the time limit: only cancellation ends this before the limit fails the test.
          try await Task.sleep(for: .seconds(120))
        }
      }
      var started = false
      for await _ in signal {
        started = true
        break
      }
      guard started else {
        Issue.record("the body ended before the request was answered: \(await task.result)")
        return
      }
      task.cancel()
      let result = await task.result
      switch result {
      case .success:
        Issue.record("expected the cancelled run to throw")
      case .failure(let error):
        guard case .body(let inner, let mismatches)? = error as? PactError else {
          Issue.record("unexpected error \(error)")
          return
        }
        #expect(inner is CancellationError)
        #expect(mismatches.isEmpty)
      }
      #expect(!fileWasWritten(in: directory))
    }
  }

  @Test("testMockService_SimpleGetRequest_RunAsyncThrows") func bodyErrorIsThrownAndWritesNothing() async throws {
    try await withTemporaryDirectory { directory in
      let error = await thrownPactError {
        try await asyncPact(directory).run(elements) { server in
          _ = try await call(server, "/elements")
          throw TestError()
        }
      }
      guard case .body(let inner, let mismatches)? = error else {
        Issue.record("unexpected result \(String(describing: error))")
        return
      }
      #expect(inner is TestError)
      #expect((inner as? TestError)?.failureReason == "Test Failure")
      #expect(mismatches.isEmpty)
      #expect(error?.description.hasPrefix("the test body threw") == true)
      #expect(!fileWasWritten(in: directory))
    }
  }
}
