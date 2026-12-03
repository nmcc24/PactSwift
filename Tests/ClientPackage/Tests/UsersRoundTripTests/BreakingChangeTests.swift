import Foundation
import PactSwiftVerifier
import Testing
import UsersProvider

/// The same consumer pact against a provider that changed. The expected texts are the Pact core's own, so a core
/// that rewords them fails these tests on purpose.
@Suite(.timeLimit(.minutes(2))) struct BreakingChangeTests {
  private static let missingName = "$ -> Actual map is missing the following keys: name"
  private static let allUsersPrefix = "- user-client: a request for all users (given two users exist): "

  private func lines(of error: ProviderVerifier.VerificationError) -> [String] {
    error.description.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
  }

  @Test func renamedFieldFailsWithAUsefulMessage() async throws {
    try await withTemporaryDirectory { directory in
      _ = try await UsersContract.writePact(into: directory)
      try await withProvider(release: .v2) { server, log in
        let error = await failure(of: options(for: server, directory: directory))
        guard let error else {
          Issue.record("verifying the renamed field should have thrown")
          return
        }
        guard case .verificationFailed(let report) = error else {
          Issue.record("expected verificationFailed, got \(error)")
          return
        }
        #expect(!report.passed)
        #expect(report.interactions.count == 4)
        func result(_ description: String) -> VerificationReport.InteractionResult? {
          report.interactions.first { $0.description == description }
        }
        #expect(result("a request for a missing user")?.passed == true)
        for description in ["a request for a user", "a request for all users", "a request to create a user"] {
          #expect(result(description)?.passed == false, "\(description)")
        }
        #expect(result("a request for a user")?.mismatches == [Self.missingName])
        #expect(result("a request to create a user")?.mismatches == [Self.missingName])

        // The order of the two array mismatches differs between builds, so they are compared as a set.
        let arrayMismatches: Set = [
          "$[0] -> Actual map is missing the following keys: name",
          "$[1] -> Actual map is missing the following keys: name",
        ]
        let everyone = result("a request for all users")?.mismatches ?? []
        #expect(everyone.count == 2)
        #expect(Set(everyone) == arrayMismatches)

        let errorLines = lines(of: error)
        #expect(errorLines.first == "provider verification failed: 3 of 4 interactions failed")
        #expect(errorLines.dropFirst().first == "- user-client: a request for a user (given a user exists): \(Self.missingName)")
        let rest = Array(errorLines.dropFirst(2))
        #expect(rest.contains("- user-client: a request to create a user (given no users exist): \(Self.missingName)"))
        #expect(rest.contains("Verifier output:"))
        let allUsersLines = rest.filter { $0.hasPrefix(Self.allUsersPrefix) }
        #expect(allUsersLines.count == 1)
        if let line = allUsersLines.first {
          #expect(Set(line.dropFirst(Self.allUsersPrefix.count).components(separatedBy: "; ")) == arrayMismatches)
        }

        // The failures came from real responses, not from state changes or connections.
        #expect(await log.stateChangeCount() == 4)
        #expect(await log.apiRequests() == expectedAPIRequests)
      }
    }
  }

  @Test func wrongStatusFailsWithTheStatus() async throws {
    try await withTemporaryDirectory { directory in
      _ = try await UsersContract.writePact(into: directory)
      try await withProvider(release: .v1, seedUser: false) { server, log in
        let error = await failure(of: options(for: server, directory: directory))
        guard let error else {
          Issue.record("verifying against a provider without the user should have thrown")
          return
        }
        guard case .verificationFailed(let report) = error else {
          Issue.record("expected verificationFailed, got \(error)")
          return
        }
        let mismatches = [
          "$ -> Actual map is missing the following keys: id, name",
          "expected 200 but was 404",
        ]
        #expect(report.interactions.count == 4)
        #expect(report.interactions.filter { !$0.passed }.map(\.description) == ["a request for a user"])
        #expect(report.interactions.first { $0.description == "a request for a user" }?.mismatches == mismatches)

        let errorLines = lines(of: error)
        #expect(errorLines.first == "provider verification failed: 1 of 4 interactions failed")
        #expect(
          errorLines.dropFirst().first
            == "- user-client: a request for a user (given a user exists): \(mismatches.joined(separator: "; "))")
        #expect(await log.requests.contains("GET /users/42"))
      }
    }
  }
}
