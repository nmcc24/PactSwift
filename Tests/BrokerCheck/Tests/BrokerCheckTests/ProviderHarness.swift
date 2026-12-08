import Foundation
import PactSwiftVerifier
import Testing
import UsersProvider

/// The body of a provider state change request, as the Pact core sends it.
private struct StateChange: Decodable {
  let state: String
  let params: [String: String]
}

private struct StateReply: Encodable {
  let id: Int
}

/// Runs `body` with the users service of `release` on a port of its own. The server also answers the state change
/// endpoint, which is test glue and not part of the service. This is the round trip tests' harness, copied: a
/// package cannot share test files with another.
func withProvider<T>(
  release: UsersService.Release,
  _ body: (HTTPServer) async throws -> T
) async throws -> T {
  let store = UsersStore()
  let service = UsersService(store: store, release: release)
  let server = try await HTTPServer.start { request in
    if request.method == "POST" && request.path == "/_pact/provider-states" {
      return await handleState(request, store: store)
    }
    return await service.handle(request)
  }
  defer { server.stop() }
  return try await body(server)
}

private func handleState(_ request: HTTPRequest, store: UsersStore) async -> HTTPResponse {
  guard let change = try? JSONDecoder().decode(StateChange.self, from: request.body) else {
    return .json(400, ["error": "the state change body is not understood"])
  }
  await store.reset()
  switch change.state {
  case "a user exists":
    guard let name = change.params["name"] else {
      return .json(400, ["error": "the state a user exists needs a name"])
    }
    let user = await store.add(name: name, email: "\(name.lowercased())@example.com")
    return .json(200, StateReply(id: user.id))
  case "two users exist":
    for name in ["Ann", "Joe"] {
      _ = await store.add(name: name, email: "\(name.lowercased())@example.com")
    }
    return .json(200, [String: String]())
  default:
    return .json(400, ["error": "unknown state \(change.state)"])
  }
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

/// A directory that exists until `body` ends.
func withTemporaryDirectory<T>(_ body: (URL) async throws -> T) async throws -> T {
  let directory = FileManager.default.temporaryDirectory
    .appending(path: "broker-check-\(UUID().uuidString)", directoryHint: .isDirectory)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: directory) }
  return try await body(directory)
}
