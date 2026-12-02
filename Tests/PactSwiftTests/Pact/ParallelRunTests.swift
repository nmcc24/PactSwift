import Foundation
import PactSwift
import Testing

private let runs = 200
private let inFlight = 32

private func runOne(_ index: Int, _ pact: Pact) async throws {
  let interaction = Interaction("run \(index)")
    .withRequest(method: .get, path: .string("/items/\(index)"))
    .willRespondWith(status: 200, body: ["index": .int(index)])
  try await pact.run(interaction) { server in
    let reply = try await call(server, "/items/\(index)")
    guard reply.status == 200 else { throw URLError(.badServerResponse) }
  }
}

/// `runs` runs, with at most `inFlight` of them going at once: each holds a listening socket and two
/// connections, and every call into the core runs on its one executor.
private func runAll(_ pact: Pact) async throws {
  try await withThrowingTaskGroup(of: Void.self) { group in
    var next = 0
    while next < min(inFlight, runs) {
      let index = next
      group.addTask { try await runOne(index, pact) }
      next += 1
    }
    while try await group.next() != nil {
      if next < runs {
        let index = next
        group.addTask { try await runOne(index, pact) }
        next += 1
      }
    }
  }
}

@Suite(.serialized, .timeLimit(.minutes(2)))
struct ParallelRunTests {
  @Test(.timeLimit(.minutes(2)))
  func twoHundredParallelRunsMerge() async throws {
    try await withTemporaryDirectory { directory in
      try await runAll(makePact(directory, mode: .merge))
      let written = try readPact(at: directory.appending(path: "web-users.json"))
      #expect(written.interactionDescriptions.count == runs)
      #expect(Set(written.interactionDescriptions).count == runs)
    }
  }

  @Test(.timeLimit(.minutes(2)))
  func twoHundredParallelRunsKeepTheStaleInteraction() async throws {
    try await withTemporaryDirectory { directory in
      try await seedPact(in: directory, consumer: "web", provider: "users", description: "stale")
      try await runAll(makePact(directory))
      let written = try readPact(at: directory.appending(path: "web-users.json"))
      #expect(written.interactionDescriptions.count == runs + 1)
      #expect(written.interactionDescriptions.contains("stale"))
    }
  }
}
