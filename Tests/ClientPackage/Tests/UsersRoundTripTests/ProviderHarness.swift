import Foundation
import PactSwiftVerifier
import Testing
import UsersProvider

/// The body of a provider state change request, as the Pact core sends it: one POST before each interaction, and
/// no request to tear the state down.
struct StateChange: Decodable, Sendable, Equatable {
  let action: String
  let params: [String: String]
  let state: String
}

/// What the provider saw.
actor RequestLog {
  /// `METHOD /path` of every request, state changes included, in arrival order.
  private(set) var requests: [String] = []
  /// The decoded state change requests.
  private(set) var stateChanges: [StateChange] = []
  /// Every user the state handler added.
  private(set) var seeded: [UserRecord] = []

  func record(request: String) { requests.append(request) }
  func record(stateChange: StateChange) { stateChanges.append(stateChange) }
  func record(seeded user: UserRecord) { seeded.append(user) }

  /// The requests that are not state changes, sorted: the order the core uses is not a contract.
  func apiRequests() -> [String] {
    requests.filter { $0 != stateChangeRequest }.sorted()
  }

  /// How many state changes the core asked for.
  func stateChangeCount() -> Int {
    requests.filter { $0 == stateChangeRequest }.count
  }
}

let stateChangeRequest = "POST /_pact/provider-states"

/// The requests the four interactions make besides their state changes, sorted.
let expectedAPIRequests = ["GET /users", "GET /users/42", "GET /users/99", "POST /users"].sorted()

private struct StateReply: Encodable {
  let id: Int
}

/// Runs `body` with the users service of `release` on a port of its own. The server also answers the state change
/// endpoint, which is test glue and not part of the service. With `seedUser` false, the state `a user exists`
/// adds nobody, as a provider that lost its data would.
func withProvider<T>(
  release: UsersService.Release,
  seedUser: Bool = true,
  _ body: (HTTPServer, RequestLog) async throws -> T
) async throws -> T {
  let store = UsersStore()
  let service = UsersService(store: store, release: release)
  let log = RequestLog()
  let server = try await HTTPServer.start { request in
    await log.record(request: "\(request.method) \(request.path)")
    if request.method == "POST" && request.path == "/_pact/provider-states" {
      return await handleState(request, store: store, log: log, seedUser: seedUser)
    }
    return await service.handle(request)
  }
  defer { server.stop() }
  return try await body(server, log)
}

private func handleState(
  _ request: HTTPRequest, store: UsersStore, log: RequestLog, seedUser: Bool
) async -> HTTPResponse {
  guard let change = try? JSONDecoder().decode(StateChange.self, from: request.body) else {
    return .json(400, ["error": "the state change body is not understood"])
  }
  await log.record(stateChange: change)
  await store.reset()
  switch change.state {
  case "a user exists":
    // The core takes ${id} of the request path from this reply. Without a user, 42 is where one would have been.
    guard seedUser else { return .json(200, StateReply(id: 42)) }
    guard let name = change.params["name"] else {
      return .json(400, ["error": "the state a user exists needs a name"])
    }
    let user = await store.add(name: name, email: "\(name.lowercased())@example.com")
    await log.record(seeded: user)
    return .json(200, StateReply(id: user.id))
  case "two users exist":
    // Neither is Mary, so only the state `a user exists` and its `name` parameter can seed her.
    for name in ["Ann", "Joe"] {
      await log.record(seeded: await store.add(name: name, email: "\(name.lowercased())@example.com"))
    }
    return .json(200, [String: String]())
  case "no users exist":
    return .json(200, [String: String]())
  default:
    return .json(400, ["error": "unknown state \(change.state)"])
  }
}

/// Verifies the pacts in `directory` against the provider listening on `server`.
func options(for server: HTTPServer, directory: URL) -> ProviderVerifier.Options {
  ProviderVerifier.Options(
    provider: .init(name: "users", url: server.baseURL, port: Int(server.port)),
    pactsSource: .directories([directory]),
    stateChangeURL: server.baseURL.appending(path: "_pact/provider-states"),
    requestTimeout: .seconds(5)
  )
}

/// What `verify` throws, or nil when it returns.
func failure(of options: ProviderVerifier.Options) async -> ProviderVerifier.VerificationError? {
  do {
    _ = try await ProviderVerifier().verify(options: options)
    return nil
  } catch let error as ProviderVerifier.VerificationError {
    return error
  } catch {
    Issue.record("unexpected error \(error)")
    return nil
  }
}

/// A directory that exists until `body` ends, so every test has its own.
func withTemporaryDirectory<T>(_ body: (URL) async throws -> T) async throws -> T {
  let directory = FileManager.default.temporaryDirectory
    .appending(path: "users-round-trip-\(UUID().uuidString)", directoryHint: .isDirectory)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: directory) }
  return try await body(directory)
}
