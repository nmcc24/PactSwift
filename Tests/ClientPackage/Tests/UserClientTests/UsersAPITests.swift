import Foundation
import PactSwift
import Testing
import UserClient

/// `Pact.run` through PactSwift's public API only, from a separate package. CI runs these in debug and in release.
@Suite(.timeLimit(.minutes(2))) struct UsersAPITests {
  private let interaction = Interaction("get user 1")
    .given("user 1 exists")
    .withRequest(method: .get, path: "/users/1")
    .willRespondWith(
      status: 200,
      headers: ["Content-Type": "application/json"],
      body: ["id": .integerLike(1), "name": .like("Mary")]
    )

  private func pact(_ directory: URL) -> Pact {
    Pact(consumer: "user-client", provider: "users", directory: directory)
  }

  private func withDirectory(_ body: (URL) async throws -> Void) async throws {
    let directory = FileManager.default.temporaryDirectory
      .appending(path: "user-client-pacts-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    try await body(directory)
  }

  @Test func fetchesAUser() async throws {
    try await withDirectory { directory in
      let user = try await pact(directory).run(interaction) { server in
        try await UsersAPI(baseURL: server.baseURL).user(id: 1)
      }
      #expect(user == User(id: 1, name: "Mary"))
      #expect(FileManager.default.fileExists(atPath: directory.appending(path: "user-client-users.json").path))
    }
  }

  /// The failure path in release: the server is stopped and the PactError crosses the module boundary.
  @Test func missingRequestFailsAndWritesNothing() async throws {
    try await withDirectory { directory in
      do {
        try await pact(directory).run(interaction) { _ in }
        Issue.record("the run should have thrown")
      } catch let error as PactError {
        guard case .verificationFailed(let failure) = error, failure.bodyError == nil else {
          Issue.record("expected verificationFailed without a body error, got \(error)")
          return
        }
        let mismatches = failure.mismatches
        #expect(!mismatches.isEmpty)
      } catch {
        Issue.record("expected a PactError, got \(error)")
      }
      #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "user-client-users.json").path))
    }
  }
}
