import Foundation
import PactSwift
import XCTest

/// The deprecated completion-handler run, as MIGRATION.md shows it.
final class MigrationCompletionXCTests: XCTestCase {
  override func setUp() {
    super.setUp()
    executionTimeAllowance = 60
  }

  private let getUsers = Interaction("A request for the users, with a completion handler")
    .given("users exist")
    .withRequest(method: .get, path: "/api/users")
    .willRespondWith(status: 200, body: ["data": .eachLike(["first_name": .like("John")])])

  @available(*, deprecated, message: "Shows the deprecated completion-handler run.")
  // docs: begin migration-completion
  func testGetUsersWithACompletionHandler() async throws {
    let pact = Pact(consumer: "Example-iOS-app", provider: "some-api-service", directory: pactDirectory)

    try await pact.run(getUsers, timeout: 5) { baseURL, done in
      let session = URLSession(configuration: .ephemeral)
      session.dataTask(with: baseURL.appending(path: "api/users")) { _, response, error in
        XCTAssertNil(error)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        done()
      }.resume()
      session.finishTasksAndInvalidate()
    }
  }
  // docs: end migration-completion
}

private let pactDirectory = FileManager.default.temporaryDirectory
  .appending(path: "pactswift-doc-examples-\(UUID().uuidString)", directoryHint: .isDirectory)
