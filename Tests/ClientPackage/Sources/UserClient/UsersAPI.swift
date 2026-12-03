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

/// What the client throws for a response it knows.
public enum UsersAPIError: Error, Equatable {
  /// The service answered `404` for this user.
  case notFound(id: Int)
}

/// A minimal API client, standing in for the code an app tests with PactSwift.
public struct UsersAPI: Sendable {
  public let baseURL: URL

  public init(baseURL: URL) {
    self.baseURL = baseURL
  }

  /// Fetches one user. Throws ``UsersAPIError/notFound(id:)`` for a `404`.
  public func user(id: Int) async throws -> User {
    let (data, response) = try await send(URLRequest(url: baseURL.appending(path: "users/\(id)")))
    if response.statusCode == 404 { throw UsersAPIError.notFound(id: id) }
    guard response.statusCode == 200 else { throw URLError(.badServerResponse) }
    return try JSONDecoder().decode(User.self, from: data)
  }

  /// Fetches every user.
  public func users() async throws -> [User] {
    let (data, response) = try await send(URLRequest(url: baseURL.appending(path: "users")))
    guard response.statusCode == 200 else { throw URLError(.badServerResponse) }
    return try JSONDecoder().decode([User].self, from: data)
  }

  /// Creates a user and returns it with the `Location` the service gave it.
  public func createUser(name: String) async throws -> (user: User, location: String) {
    var request = URLRequest(url: baseURL.appending(path: "users"))
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONEncoder().encode(NewUser(name: name))
    let (data, response) = try await send(request)
    guard response.statusCode == 201, let location = response.value(forHTTPHeaderField: "Location") else {
      throw URLError(.badServerResponse)
    }
    return (try JSONDecoder().decode(User.self, from: data), location)
  }

  private struct NewUser: Encodable {
    let name: String
  }

  private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
    let session = URLSession(configuration: .ephemeral)
    defer { session.finishTasksAndInvalidate() }
    let (data, response) = try await session.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
    return (data, http)
  }
}
