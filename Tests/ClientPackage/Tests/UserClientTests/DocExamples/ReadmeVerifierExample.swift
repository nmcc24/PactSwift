// docs: begin verifier-quick-start
import Foundation
import PactSwiftVerifier
import Testing

/// Runs where the provider runs: set USERS_PROVIDER_PORT to its port on 127.0.0.1.
@Suite(
  .enabled(if: ProcessInfo.processInfo.environment["USERS_PROVIDER_PORT"] != nil),
  .timeLimit(.minutes(5))
)
struct UsersProviderVerificationTests {
  @Test func verifiesTheUsersProvider() async throws {
    let port = try #require(ProcessInfo.processInfo.environment["USERS_PROVIDER_PORT"].flatMap { Int($0) })
    let pacts = URL(filePath: #filePath)
      .deletingLastPathComponent()
      .appending(path: "Pacts", directoryHint: .isDirectory)
    let options = ProviderVerifier.Options(
      provider: .init(name: "Users API", url: URL(string: "http://127.0.0.1")!, port: port),
      pactsSource: .directories([pacts])
    )
    // Throws a VerificationError, which fails the test, when the provider does not honour the pacts.
    try await ProviderVerifier().verify(options: options)
  }
}
// docs: end verifier-quick-start
