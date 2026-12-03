import Foundation
import PactSwift
import Testing
import UserClient

/// The consumer side: what `UsersAPI` expects of the users service, written as a pact file.
enum UsersContract {
  static let consumer = "user-client"
  static let provider = "users"
  static let fileName = "user-client-users.json"

  /// Runs each interaction against a mock server and the client, and returns the pact file they wrote together.
  static func writePact(into directory: URL) async throws -> URL {
    let pact = Pact(
      consumer: consumer, provider: provider, writer: PactFileWriter(mode: .merge), directory: directory)

    let mary = Interaction("a request for a user")
      .given("a user exists", ["name": "Mary"])
      .withRequest(method: .get, path: .fromProviderState("/users/${id}", example: "/users/1"))
      .willRespondWith(
        status: 200,
        headers: ["Content-Type": "application/json"],
        body: ["id": .integerLike(1), "name": .like("Mary")]
      )
    let user = try await pact.run(mary) { server in
      try await UsersAPI(baseURL: server.baseURL).user(id: 1)
    }
    #expect(user == UserClient.User(id: 1, name: "Mary"))

    let everyone = Interaction("a request for all users")
      .given("two users exist")
      .withRequest(method: .get, path: "/users")
      .willRespondWith(
        status: 200,
        headers: ["Content-Type": "application/json"],
        body: .eachLike(["id": .integerLike(1), "name": .like("Mary")], min: 1)
      )
    let users = try await pact.run(everyone) { server in
      try await UsersAPI(baseURL: server.baseURL).users()
    }
    #expect(users == [UserClient.User(id: 1, name: "Mary")])

    let missing = Interaction("a request for a missing user")
      .given("no users exist")
      .withRequest(method: .get, path: "/users/99")
      .willRespondWith(
        status: 404,
        headers: ["Content-Type": "application/json"],
        body: ["error": .like("user 99 not found")]
      )
    let missingError = try await pact.run(missing) { server -> UsersAPIError? in
      do {
        _ = try await UsersAPI(baseURL: server.baseURL).user(id: 99)
        return nil
      } catch let error as UsersAPIError {
        return error
      }
    }
    #expect(missingError == UsersAPIError.notFound(id: 99))

    let create = Interaction("a request to create a user")
      .given("no users exist")
      .withRequest(
        method: .post,
        path: "/users",
        headers: ["Content-Type": "application/json"],
        body: ["name": .like("Ann")]
      )
      .willRespondWith(
        status: 201,
        headers: [
          "Content-Type": "application/json",
          "Location": .regex("^/users/[0-9]+$", example: "/users/1"),
        ],
        body: ["id": .integerLike(1), "name": .like("Ann")]
      )
    let created = try await pact.run(create) { server in
      try await UsersAPI(baseURL: server.baseURL).createUser(name: "Ann")
    }
    #expect(created.user == UserClient.User(id: 1, name: "Ann"))
    #expect(created.location == "/users/1")

    return directory.appending(path: fileName)
  }
}
