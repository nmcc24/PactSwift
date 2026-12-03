// docs: begin quick-start-xctest
import Foundation
import PactSwift
import XCTest

final class UserPactXCTests: XCTestCase {
  struct User: Decodable {
    let id: Int
    let name: String
  }

  override func setUp() {
    super.setUp()
    executionTimeAllowance = 60
  }

  func testFetchesAUser() async throws {
    let interaction = Interaction("a request for user 2")
      .given("user 2 exists")
      .withRequest(method: .get, path: "/users/2")
      .willRespondWith(
        status: 200,
        headers: ["Content-Type": "application/json"],
        body: ["id": .integerLike(2), "name": .like("Joe")]
      )
    let pact = Pact(consumer: "my-app", provider: "users", directory: pactDirectory)

    try await pact.run(interaction) { server in
      let (data, _) = try await URLSession.shared.data(from: server.baseURL.appending(path: "users/2"))
      let user = try JSONDecoder().decode(User.self, from: data)
      XCTAssertEqual(user.id, 2)
      XCTAssertEqual(user.name, "Joe")
    }
  }
}
// docs: end quick-start-xctest

// The README chooses the directory as shown in "Pact files and parallel test runs". The tests write to a folder of
// their own per process instead, so that a run leaves nothing next to the source and nothing piles up between runs.
private let pactDirectory = FileManager.default.temporaryDirectory
  .appending(path: "pactswift-doc-examples-\(UUID().uuidString)", directoryHint: .isDirectory)
