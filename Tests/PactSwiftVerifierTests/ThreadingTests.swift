import Foundation
import PactFFI
import PactSwiftVerifier
import Testing

private func path(_ url: URL) -> String { url.path(percentEncoded: false) }

/// Starts a mock server through the core, then stops it: calls that take the core's two mock-server locks.
@PactCoreActor
private func mockServerRoundTrip() async throws {
  let handle = try PactHandle(
    consumer: "verifier-tests", provider: "lock-probe", pactSwiftVersion: PactSwiftVersion.current)
  try handle.add(
    InteractionPayload(
      description: "a probe", request: RequestPayload(method: "GET", path: "/probe"),
      response: ResponsePayload(status: 200)))
  let server = try handle.start(tls: false)
  await server.shutdown()
}

@Suite("VerificationThreading", .timeLimit(.minutes(1)))
struct ThreadingTests {
  @Test
  func mockServersRunDuringAVerification() async throws {
    try await withTemporaryDirectory { directory in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: directory)
      let gate = Gate()
      let (arrivals, arrived) = AsyncStream.makeStream(of: Void.self)
      let provider = Pacts.provider()
      let handler: @Sendable (StubRequest) async -> StubResponse = { request in
        if request.path.hasPrefix("/users/") {
          arrived.yield()
          await gate.wait()
        }
        return await provider(request)
      }

      try await withStubServer(handler) { server in
        let options = server.options(.files([path(file)]), requestTimeout: .seconds(30))
        async let report = ProviderVerifier().verify(options: options)

        // The verification is now blocked in the core, waiting for the provider's answer.
        for await _ in arrivals { break }
        let clock = ContinuousClock()
        let start = clock.now
        try await mockServerRoundTrip()
        let elapsed = clock.now - start

        await gate.open()
        let finished = try await report
        #expect(elapsed < .seconds(5), "a mock server waited \(elapsed) for a verification in flight")
        #expect(finished.passed)
      }
    }
  }

  @Test
  func parallelVerificationsAllPass() async throws {
    try await withTemporaryDirectory { directory in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: directory)
      try await withStubServer(Pacts.provider()) { server in
        let options = server.options(.files([path(file)]))
        let reports = try await withThrowingTaskGroup(of: VerificationReport.self) { group in
          for _ in 0..<4 {
            group.addTask { try await ProviderVerifier().verify(options: options) }
          }
          var reports: [VerificationReport] = []
          for try await report in group { reports.append(report) }
          return reports
        }

        #expect(reports.count == 4)
        #expect(reports.allSatisfy { $0.passed })
        #expect(await server.requestLines() == Array(repeating: "GET /users/1", count: 4))
      }
    }
  }

  @Test
  func cancelledBeforeStartThrowsCancelled() async throws {
    try await withTemporaryDirectory { directory in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: directory)
      try await withStubServer(Pacts.provider()) { server in
        let options = server.options(.files([path(file)]))
        let task = Task {
          // Cancelling ends the sleep at once; the verification then finds the task cancelled.
          _ = try? await Task.sleep(for: .seconds(60))
          return try await ProviderVerifier().verify(options: options)
        }
        task.cancel()

        do {
          _ = try await task.value
          Issue.record("a task cancelled before the run should not return a report")
        } catch let error as ProviderVerifier.VerificationError {
          guard case .cancelled = error else {
            Issue.record("expected cancelled, got \(error)")
            return
          }
        } catch {
          Issue.record("expected a VerificationError, got \(error)")
        }
        #expect(await server.requestLines().isEmpty)
      }
    }
  }

  @Test
  func slowProviderFailsAtTheRequestTimeout() async throws {
    try await withTemporaryDirectory { directory in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: directory)
      let handler: @Sendable (StubRequest) async -> StubResponse = { _ in
        _ = try? await Task.sleep(for: .seconds(20))
        return .json(200, #"{"id": 42, "name": "Ann"}"#)
      }
      try await withStubServer(handler) { server in
        let options = server.options(.files([path(file)]), requestTimeout: .seconds(1))
        let clock = ContinuousClock()
        let start = clock.now
        let error = await failure(of: options)
        let elapsed = clock.now - start

        let report = try #require(error?.failedReport)
        #expect(elapsed < .seconds(15), "the verification took \(elapsed) with a request timeout of 1 s")
        #expect(report.interactions.count == 1)
        #expect(report.interactions.first?.passed == false)
        #expect(report.interactions.first?.mismatches.first?.contains("error sending request") == true)
      }
    }
  }
}
