import Foundation
import PactFFI
import PactSwift
import Testing

@Suite("Pact core merge", .timeLimit(.minutes(2)))
struct PactFileMergeTests {
  /// One handle's interactions, written merging into the pact file (`overwrite: false`), as the Pact core does for
  /// an earlier test run.
  @PactCoreActor
  private func coreWrite(_ descriptions: [String], state: String?, into directory: URL) async throws {
    let handle = try PactHandle(consumer: "web", provider: "users", pactSwiftVersion: "seed")
    for description in descriptions {
      try handle.add(
        InteractionPayload(
          description: description,
          providerStates: state.map { [ProviderStatePayload(name: $0)] } ?? [],
          request: RequestPayload(method: "GET", path: "/" + description),
          response: ResponsePayload(status: 200)
        )
      )
    }
    let server = try handle.start(tls: false)
    do {
      try RunningServer.writePact(port: server.port, to: directory.path, overwrite: false)
    } catch {
      await server.shutdown()
      throw error
    }
    await server.shutdown()
  }

  /// Each description with the lists of provider-state names of its interactions, sorted (`[]` first).
  private func variants(_ pact: TestJSON) -> [String: [[String]]] {
    var result: [String: [[String]]] = [:]
    for interaction in pact["interactions"]?.items ?? [] {
      guard let description = interaction["description"]?.string else { continue }
      let names = (interaction["providerStates"]?.items ?? []).compactMap { $0["name"]?.string }
      result[description, default: []].append(names)
    }
    return result.mapValues { lists in lists.sorted { $0.lexicographicallyPrecedes($1) } }
  }

  @Test func aStatelessInteractionReplacesAStatefulOne() async throws {
    try await withTemporaryDirectory { directory in
      try await coreWrite(["get user"], state: "a user exists", into: directory)
      try await coreWrite(["get user"], state: nil, into: directory)
      let pact = try readPact(at: directory.appending(path: "web-users.json"))
      #expect(variants(pact) == ["get user": [[]]])
    }
  }

  @Test func aStatefulInteractionJoinsAStatelessOne() async throws {
    try await withTemporaryDirectory { directory in
      try await coreWrite(["get user"], state: nil, into: directory)
      try await coreWrite(["get user"], state: "a user exists", into: directory)
      let pact = try readPact(at: directory.appending(path: "web-users.json"))
      #expect(variants(pact) == ["get user": [[], ["a user exists"]]])
    }
  }

  // F-73. Three variants per description is the shape whose order is inconsistent for the core's comparator. The
  // file is written by core merges, as earlier test runs would write it, and it is one ascending run for the sort,
  // so this pins the realistic core-written shape and does not exercise the sort's merge path.
  @Test func aLargeFileWithSharedDescriptionsMergesAgain() async throws {
    try await withTemporaryDirectory { directory in
      let file = directory.appending(path: "web-users.json")
      let names = (0..<24).map { "item-" + ($0 < 10 ? "0" : "") + String($0) }
      try await coreWrite(names, state: nil, into: directory)
      #expect(try readPact(at: file)["interactions"]?.items?.count == 24)
      try await coreWrite(names, state: "state-a", into: directory)
      #expect(try readPact(at: file)["interactions"]?.items?.count == 48)
      try await coreWrite(names, state: "state-b", into: directory)
      #expect(try readPact(at: file)["interactions"]?.items?.count == 72)

      try await makePact(directory, mode: .merge).run(getUser) { server in
        _ = try await call(server, "/users/1")
      }

      let pact = try readPact(at: file)
      #expect(pact["interactions"]?.items?.count == 73)
      let merged = variants(pact)
      for name in names {
        #expect(merged[name] == [[], ["state-a"], ["state-b"]])
      }
    }
  }
}
