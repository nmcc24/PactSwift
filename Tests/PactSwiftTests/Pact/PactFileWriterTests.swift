import Foundation
import PactSwift
import Testing

private func interaction(_ description: String, path: String? = nil, body: PactValue? = nil) -> Interaction {
  Interaction(description)
    .withRequest(method: .get, path: .string(path ?? "/" + description.replacingOccurrences(of: " ", with: "-")))
    .willRespondWith(status: 200, body: body)
}

private func run(_ pact: Pact, _ interactions: Interaction...) async throws {
  try await pact.run(interactions) { server in
    for interaction in interactions {
      let path = interaction.description.replacingOccurrences(of: " ", with: "-")
      _ = try await call(server, "/" + path)
    }
  }
}

private func pactFile(_ directory: URL) -> URL {
  directory.appending(path: "web-users.json")
}

@Test func mergeKeepsExistingInteractions() async throws {
  try await withTemporaryDirectory { directory in
    try await seedPact(in: directory, consumer: "web", provider: "users", description: "seeded")
    try await run(makePact(directory, mode: .merge), interaction("fresh"))
    #expect(try readPact(at: pactFile(directory)).interactionDescriptions == ["fresh", "seeded"])
  }
}

@Test func resetOnFirstWriteReplacesThenMerges() async throws {
  try await withTemporaryDirectory { directory in
    try await seedPact(in: directory, consumer: "web", provider: "users", description: "stale")
    let pact = makePact(directory, mode: .resetOnFirstWrite)
    try await run(pact, interaction("a"))
    #expect(try readPact(at: pactFile(directory)).interactionDescriptions == ["a"])
    try await run(pact, interaction("b"))
    #expect(try readPact(at: pactFile(directory)).interactionDescriptions == ["a", "b"])
  }
}

@Test func resetOnFirstWriteIntoAMissingDirectory() async throws {
  try await withTemporaryDirectory { directory in
    let missing = directory.appending(path: "not/yet", directoryHint: .isDirectory)
    let pact = makePact(missing, mode: .resetOnFirstWrite)
    try await run(pact, interaction("a"))
    try await run(pact, interaction("b"))
    #expect(try readPact(at: pactFile(missing)).interactionDescriptions == ["a", "b"])
  }
}

@Test func failedFirstResetStillResets() async throws {
  try await withTemporaryDirectory { directory in
    let blocker = pactFile(directory)
    try FileManager.default.createDirectory(at: blocker, withIntermediateDirectories: true)
    let pact = makePact(directory, mode: .resetOnFirstWrite)
    let error = await thrownPactError { try await run(pact, interaction("lost")) }
    // The run must fail at the write itself, so the registry is the thing under test.
    guard case .pactFileWriteFailed(_, let code, _)? = error, code == 2 else {
      Issue.record("expected pactFileWriteFailed with code 2, got \(String(describing: error))")
      return
    }

    try FileManager.default.removeItem(at: blocker)
    try await seedPact(in: directory, consumer: "web", provider: "users", description: "stale")
    try await run(pact, interaction("a"))
    #expect(try readPact(at: blocker).interactionDescriptions == ["a"])
  }
}

@Test func mergingTheSameInteractionTwice() async throws {
  try await withTemporaryDirectory { directory in
    // Each run encodes a new random example for the UUID, so the two writes store different bodies.
    let same = Interaction("same")
      .withRequest(method: .get, path: "/same")
      .willRespondWith(status: 200, body: ["id": .randomUUID()])
    let pact = makePact(directory, mode: .merge)
    func storedId() throws -> String? {
      try readPact(at: pactFile(directory))["interactions"]?.items?.first?["response"]?["body"]?["id"]?.string
    }

    try await pact.run(same) { server in _ = try await call(server, "/same") }
    let first = try storedId()
    try await pact.run(same) { server in _ = try await call(server, "/same") }
    let second = try storedId()

    #expect(try readPact(at: pactFile(directory)).interactionDescriptions == ["same"])
    #expect(first != nil)
    #expect(second != nil)
    #expect(first != second)
  }
}

@Test func differentInteractionReusingADescriptionThrows() async throws {
  try await withTemporaryDirectory { directory in
    let pact = makePact(directory, mode: .merge)
    let first = interaction("same", path: "/same", body: ["version": 1])
    let second = interaction("same", path: "/same", body: ["version": 2])
    try await pact.run(first) { server in _ = try await call(server, "/same") }

    let error = await thrownPactError {
      try await pact.run(second) { server in _ = try await call(server, "/same") }
    }
    guard case .invalidInteraction(let description, let reason)? = error else {
      Issue.record("unexpected result \(String(describing: error))")
      return
    }
    #expect(description == "same")
    #expect(
      reason.hasPrefix("another test in this process already wrote this description and these provider-state names to ")
    )
    let written = try readPact(at: pactFile(directory))
    #expect(written["interactions"]?.items?.first?["response"]?["body"]?["version"]?.number == 1)
  }
}
