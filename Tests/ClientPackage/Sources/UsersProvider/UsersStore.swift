import Foundation

/// A user as the service stores and returns it.
public struct UserRecord: Codable, Sendable, Equatable {
  public let id: Int
  public let name: String
  public let email: String

  public init(id: Int, name: String, email: String) {
    self.id = id
    self.name = name
    self.email = email
  }
}

/// The users, in memory. Ids increase from `firstID`.
public actor UsersStore {
  private let firstID: Int
  private var nextID: Int
  private var users: [Int: UserRecord] = [:]

  public init(firstID: Int = 42) {
    self.firstID = firstID
    nextID = firstID
  }

  /// Removes every user and starts the ids again at `firstID`.
  public func reset() {
    users = [:]
    nextID = firstID
  }

  public func add(name: String, email: String) -> UserRecord {
    let record = UserRecord(id: nextID, name: name, email: email)
    nextID += 1
    users[record.id] = record
    return record
  }

  public func user(id: Int) -> UserRecord? {
    users[id]
  }

  /// Every user, sorted by id.
  public func all() -> [UserRecord] {
    users.values.sorted { $0.id < $1.id }
  }
}
