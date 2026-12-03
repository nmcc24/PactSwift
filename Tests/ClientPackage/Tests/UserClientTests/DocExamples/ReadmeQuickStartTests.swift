// docs: begin quick-start-swift-testing
import Foundation
import PactSwift
import Testing

@Suite(.timeLimit(.minutes(1)))
struct UserPactTests {
  struct User: Decodable {
    let id: Int
    let name: String
  }

  @Test func fetchesAUser() async throws {
    let interaction = Interaction("a request for user 1")
      .given("user 1 exists")
      .withRequest(method: .get, path: "/users/1")
      .willRespondWith(
        status: 200,
        headers: ["Content-Type": "application/json"],
        body: ["id": .integerLike(1), "name": .like("Mary")]
      )
    let pact = Pact(consumer: "my-app", provider: "users", directory: pactDirectory)

    try await pact.run(interaction) { server in
      let (data, _) = try await URLSession.shared.data(from: server.baseURL.appending(path: "users/1"))
      let user = try JSONDecoder().decode(User.self, from: data)
      #expect(user.id == 1)
      #expect(user.name == "Mary")
    }
  }
}
// docs: end quick-start-swift-testing

// The README chooses the directory as shown in "Pact files and parallel test runs". The tests write to a folder of
// their own per process instead, so that a run leaves nothing next to the source and nothing piles up between runs.
private let pactDirectory = FileManager.default.temporaryDirectory
  .appending(path: "pactswift-doc-examples-\(UUID().uuidString)", directoryHint: .isDirectory)
