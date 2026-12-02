import Foundation

/// A user as the users service returns it.
public struct User: Decodable, Sendable, Equatable {
  public let id: Int
  public let name: String

  public init(id: Int, name: String) {
    self.id = id
    self.name = name
  }
}

/// A minimal API client, standing in for the code an app tests with PactSwift.
public struct UsersAPI: Sendable {
  public let baseURL: URL

  public init(baseURL: URL) {
    self.baseURL = baseURL
  }

  public func user(id: Int) async throws -> User {
    let session = URLSession(configuration: .ephemeral)
    defer { session.finishTasksAndInvalidate() }
    let (data, response) = try await session.data(from: baseURL.appending(path: "users/\(id)"))
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
    return try JSONDecoder().decode(User.self, from: data)
  }
}
