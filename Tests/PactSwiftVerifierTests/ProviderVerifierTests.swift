import Foundation
import PactSwiftVerifier
import Testing

@Suite("ProviderVerifier", .timeLimit(.minutes(1)))
struct ProviderVerifierTests {
  @Test("testVerifyProviderReturnsSuccess")
  func verifyReturnsTheReportOnSuccess() async throws {
    try await withTemporaryDirectory { directory in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: directory)
      try await withStubServer(Pacts.provider()) { server in
        let report = try await ProviderVerifier().verify(
          options: server.options(.files([file])))

        #expect(report.passed)
        #expect(report.interactions.count == 1)
        #expect(report.interactions.first?.description == "a request for user 1")
        #expect(report.interactions.first?.passed == true)
        #expect(report.interactions.first?.consumer == Pacts.consumer)
        #expect(await server.requestLines() == ["GET /users/1"])
      }
    }
  }

  @Test("testVerifyProviderReturnsError")
  func invalidOptionsThrowBeforeTheCore() async {
    let options = ProviderVerifier.Options(provider: .init(port: 0), pactsSource: .files([URL(filePath: "/a.json")]))
    let error = await failure(of: options)
    guard case .invalidOptions(let invalid)? = error else {
      Issue.record("expected invalidOptions, got \(String(describing: error))")
      return
    }
    let reason = invalid.reason
    #expect(reason == "the provider port 0 is not in 1...65535")
  }

  @Test
  func invalidOptionsAreReportedBeforeCancellation() async {
    let options = ProviderVerifier.Options(provider: .init(port: 0), pactsSource: .files([URL(filePath: "/a.json")]))
    let task = Task {
      // Cancelling ends the sleep at once; the options are still checked before the cancellation.
      _ = try? await Task.sleep(for: .seconds(60))
      return try await ProviderVerifier().verify(options: options)
    }
    task.cancel()

    do {
      _ = try await task.value
      Issue.record("invalid options should throw")
    } catch let error as ProviderVerifier.VerificationError {
      guard case .invalidOptions = error else {
        Issue.record("expected invalidOptions, got \(error)")
        return
      }
    } catch {
      Issue.record("expected invalidOptions before the cancellation, got \(error)")
    }
  }

  @Test("testVerifyingProviderFailureTriggersCompletionBlock")
  func failedVerificationThrowsWithTheMismatch() async throws {
    try await withTemporaryDirectory { directory in
      let file = try Pacts.write(Pacts.user(), named: "user.json", in: directory)
      try await withStubServer(Pacts.provider(status: 500)) { server in
        let error = await failure(of: server.options(.files([file])))
        let report = try #require(error?.failedReport)

        #expect(!report.passed)
        #expect(report.interactions.count == 1)
        #expect(report.interactions.first?.passed == false)
        #expect(report.interactions.first?.mismatches == ["expected 200 but was 500"])
        let lines = String(describing: try #require(error)).split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines.first == "provider verification failed: 1 of 1 interactions failed")
        #expect(lines.dropFirst().first?.hasPrefix("- \(Pacts.consumer): a request for user 1") == true)
      }
    }
  }
}
