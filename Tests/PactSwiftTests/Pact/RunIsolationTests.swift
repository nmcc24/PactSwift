import Foundation
import PactSwift
import Testing

/// A caller isolated to an actor. Each body touches the actor's state with no `await`, so it compiles only because it
/// runs on the actor, and `assertIsolated` checks that at run time.
private actor Ledger {
  private(set) var requests = 0

  func recordVariadic(_ pact: Pact) async throws -> Int {
    try await pact.run(getUser) { server in
      self.assertIsolated("the body runs on the calling actor")
      _ = try await call(server, "/users/1")
      requests += 1
    }
    return requests
  }

  func recordArray(_ pact: Pact) async throws -> Int {
    try await pact.run([getUser]) { server in
      self.assertIsolated("the body runs on the calling actor")
      _ = try await call(server, "/users/1")
      requests += 1
    }
    return requests
  }
}

@MainActor private final class MainActorTally {
  var value = 0
}

private final class Tally {
  var value = 0
}

private func pactFileExists(in directory: URL) -> Bool {
  FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path)
}

/// `run` takes the isolation of its caller: no `isolation:` parameter, for either overload. The variadic form on the
/// main actor and without isolation is covered by `RunTests.mainActorBody` and `RunTests.nonSendableCapture`.
@Suite("Isolation of the run body", .timeLimit(.minutes(2)))
struct RunIsolationTests {
  @Test func actorCallerVariadic() async throws {
    try await withTemporaryDirectory { directory in
      let requests = try await Ledger().recordVariadic(makePact(directory))
      #expect(requests == 1)
      #expect(pactFileExists(in: directory))
    }
  }

  @Test func actorCallerArray() async throws {
    try await withTemporaryDirectory { directory in
      let requests = try await Ledger().recordArray(makePact(directory))
      #expect(requests == 1)
      #expect(pactFileExists(in: directory))
    }
  }

  @MainActor @Test func mainActorCallerArray() async throws {
    // No closure in between: the body is the only closure that has to run on the main actor.
    let directory = FileManager.default.temporaryDirectory
      .appending(path: "pactswift-\(UUID().uuidString)", directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: directory) }
    let counter = MainActorTally()
    try await makePact(directory).run([getUser]) { server in
      MainActor.assertIsolated("the body runs on the main actor")
      _ = try await call(server, "/users/1")
      counter.value += 1
    }
    #expect(counter.value == 1)
    #expect(pactFileExists(in: directory))
  }

  @Test func nonisolatedCallerArray() async throws {
    try await withTemporaryDirectory { directory in
      let counter = Tally()
      try await makePact(directory).run([getUser]) { server in
        _ = try await call(server, "/users/1")
        counter.value += 1
      }
      #expect(counter.value == 1)
      #expect(pactFileExists(in: directory))
    }
  }
}

/// Never called: pins the call shapes of `run` at compile time.
private func runCallShapesCompile(_ pact: Pact) async throws {
  try await pact.run(getUser) { _ in }
  try await pact.run(getUser, getUser) { _ in }
  try await pact.run([getUser]) { _ in }
  try await pact.run(getUser, body: { _ in })
  try await pact.run([getUser], body: { _ in })
  let check: (MockServer) async throws -> Int = { _ in 1 }
  _ = try await pact.run(getUser, body: check)
}
