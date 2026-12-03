import Foundation

/// The users API: `GET /users`, `GET /users/{id}` and `POST /users`, as JSON.
public struct UsersService: Sendable {
  /// The version of the API the service speaks.
  public enum Release: Sendable {
    /// Users have the keys `id`, `name` and `email`.
    case v1
    /// Users have the keys `id`, `fullName` and `email`: `name` was renamed.
    case v2
  }

  private let store: UsersStore
  private let release: Release

  public init(store: UsersStore, release: Release = .v1) {
    self.store = store
    self.release = release
  }

  public func handle(_ request: HTTPRequest) async -> HTTPResponse {
    let parts = request.path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    switch (request.method, parts) {
    case ("GET", ["users"]):
      let users = await store.all()
      return .json(200, users.map { Body(record: $0, release: release) })
    case ("POST", ["users"]):
      return await create(request)
    case ("GET", _) where parts.count == 2 && parts[0] == "users":
      return await fetch(parts[1])
    default:
      return Self.failure(404, "no route")
    }
  }

  private func fetch(_ rawID: String) async -> HTTPResponse {
    guard let id = Int(rawID) else { return Self.failure(400, "user id \(rawID) is not an integer") }
    guard let record = await store.user(id: id) else { return Self.failure(404, "user \(id) not found") }
    return .json(200, Body(record: record, release: release))
  }

  private func create(_ request: HTTPRequest) async -> HTTPResponse {
    guard let new = try? JSONDecoder().decode(NewUser.self, from: request.body) else {
      return Self.failure(400, "the body must be a JSON object with a name")
    }
    let record = await store.add(name: new.name, email: "\(new.name.lowercased())@example.com")
    return .json(201, Body(record: record, release: release), headers: ["Location": "/users/\(record.id)"])
  }

  private static func failure(_ status: Int, _ message: String) -> HTTPResponse {
    .json(status, ErrorBody(error: message))
  }

  private struct NewUser: Decodable {
    let name: String
  }

  private struct ErrorBody: Encodable {
    let error: String
  }

  /// A user as a release writes it.
  private struct Body: Encodable {
    let record: UserRecord
    let release: Release

    private enum Keys: String, CodingKey { case id, name, fullName, email }

    func encode(to encoder: any Encoder) throws {
      var container = encoder.container(keyedBy: Keys.self)
      try container.encode(record.id, forKey: .id)
      switch release {
      case .v1: try container.encode(record.name, forKey: .name)
      case .v2: try container.encode(record.name, forKey: .fullName)
      }
      try container.encode(record.email, forKey: .email)
    }
  }
}
