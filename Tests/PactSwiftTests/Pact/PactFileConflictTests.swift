import Foundation
import PactSwift
import Testing

private final class RunCounter {
  var value = 0
}

private func getUserWith(_ state: String?, status: Int = 200) -> Interaction {
  var interaction = Interaction("get user")
  if let state { interaction = interaction.given(state) }
  return interaction
    .withRequest(method: .get, path: "/users/1")
    .willRespondWith(status: status)
}

private func run(_ pact: Pact, _ interaction: Interaction, counter: RunCounter) async throws {
  try await pact.run(interaction) { server in
    _ = try await call(server, "/users/1")
    counter.value += 1
  }
}

private func expectMixedStates(
  _ error: PactError?,
  earlierHas: String,
  sourceLocation: SourceLocation = #_sourceLocation
) {
  guard case .invalidInteraction(let description, let reason)? = error else {
    Issue.record("unexpected result \(String(describing: error))", sourceLocation: sourceLocation)
    return
  }
  #expect(description == "get user", sourceLocation: sourceLocation)
  #expect(
    reason.hasPrefix("another test in this process already wrote this description \(earlierHas) provider states to "),
    sourceLocation: sourceLocation
  )
}

private func interactions(in directory: URL, consumer: String = "web", provider: String = "users") throws -> [TestJSON] {
  try readPact(at: directory.appending(path: "\(consumer)-\(provider).json"))["interactions"]?.items ?? []
}

@Suite("Pact file conflicts", .timeLimit(.minutes(2)))
struct PactFileConflictTests {
  @Test func statelessAfterStatefulThrowsBeforeTheBody() async throws {
    try await withTemporaryDirectory { directory in
      let pact = makePact(directory)
      let counter = RunCounter()
      try await run(pact, getUserWith("a user exists"), counter: counter)
      counter.value = 0

      let error = await thrownPactError { try await run(pact, getUserWith(nil), counter: counter) }
      expectMixedStates(error, earlierHas: "with")
      #expect(counter.value == 0)
      let written = try interactions(in: directory)
      #expect(written.count == 1)
      #expect(written.first?["providerStates"]?.items?.first?["name"]?.string == "a user exists")
    }
  }

  @Test func statefulAfterStatelessThrowsBeforeTheBody() async throws {
    try await withTemporaryDirectory { directory in
      let pact = makePact(directory)
      let counter = RunCounter()
      try await run(pact, getUserWith(nil), counter: counter)
      counter.value = 0

      let error = await thrownPactError { try await run(pact, getUserWith("a user exists"), counter: counter) }
      expectMixedStates(error, earlierHas: "without")
      #expect(counter.value == 0)
      let written = try interactions(in: directory)
      #expect(written.count == 1)
      #expect(written.first?["providerStates"] == nil)
    }
  }

  @Test func otherStateNamesShareADescription() async throws {
    try await withTemporaryDirectory { directory in
      let pact = makePact(directory)
      let counter = RunCounter()
      try await run(pact, getUserWith("a"), counter: counter)
      try await run(pact, getUserWith("b"), counter: counter)
      let states = try interactions(in: directory).compactMap {
        $0["providerStates"]?.items?.first?["name"]?.string
      }
      #expect(states.sorted() == ["a", "b"])
    }
  }

  @Test func sameStatelessInteractionAgainIsFine() async throws {
    try await withTemporaryDirectory { directory in
      let pact = makePact(directory)
      let counter = RunCounter()
      try await run(pact, getUserWith(nil), counter: counter)
      try await run(pact, getUserWith(nil), counter: counter)
      #expect(try interactions(in: directory).count == 1)
    }
  }

  // Comparator row 4: the same state names are the same interaction.
  @Test func sameStatefulInteractionAgainIsFine() async throws {
    try await withTemporaryDirectory { directory in
      let pact = makePact(directory)
      let counter = RunCounter()
      try await run(pact, getUserWith("a"), counter: counter)
      try await run(pact, getUserWith("a"), counter: counter)
      let written = try interactions(in: directory)
      #expect(written.count == 1)
      #expect(written.first?["providerStates"]?.items?.first?["name"]?.string == "a")
    }
  }

  // F-16: the same description and state names with a different interaction.
  @Test func reusedDescriptionThrowsBeforeTheBody() async throws {
    try await withTemporaryDirectory { directory in
      let pact = makePact(directory)
      let counter = RunCounter()
      try await run(pact, getUserWith("a"), counter: counter)
      counter.value = 0

      let error = await thrownPactError { try await run(pact, getUserWith("a", status: 201), counter: counter) }
      guard case .invalidInteraction(let description, let reason)? = error else {
        Issue.record("unexpected result \(String(describing: error))")
        return
      }
      #expect(description == "get user")
      #expect(
        reason.hasPrefix(
          "another test in this process already wrote this description and these provider-state names to "
        )
      )
      #expect(counter.value == 0)
      #expect(try interactions(in: directory).first?["response"]?["status"]?.number == 200)
    }
  }

  @Test func conflictsArePerPactFile() async throws {
    try await withTemporaryDirectory { directory in
      let counter = RunCounter()
      try await run(makePact(directory, provider: "users"), getUserWith("a"), counter: counter)
      try await run(makePact(directory, provider: "admins"), getUserWith(nil), counter: counter)
      let files = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
      #expect(files == ["web-admins.json", "web-users.json"])
      #expect(try interactions(in: directory, provider: "users").count == 1)
      #expect(try interactions(in: directory, provider: "admins").count == 1)
    }
  }

  // After the fix, this shows that the early check computes the same key as the write. On the base it fails only
  // because the registry's keys differ.
  @Test func aDirectoryCreatedByAnEarlierRunIsChecked() async throws {
    try await withTemporaryDirectory { directory in
      let created = directory.appending(path: "new", directoryHint: .isDirectory)
      let pact = makePact(created)
      let counter = RunCounter()
      try await run(pact, getUserWith("a"), counter: counter)
      counter.value = 0

      let error = await thrownPactError { try await run(pact, getUserWith(nil), counter: counter) }
      expectMixedStates(error, earlierHas: "with")
      #expect(counter.value == 0)
    }
  }

  // The early check skips a directory that does not exist; the write checks again once it exists.
  @Test func aDeletedDirectoryIsStillCheckedAtTheWrite() async throws {
    try await withTemporaryDirectory { directory in
      let created = directory.appending(path: "new", directoryHint: .isDirectory)
      let pact = makePact(created)
      let counter = RunCounter()
      try await run(pact, getUserWith("a"), counter: counter)
      try FileManager.default.removeItem(at: created)
      counter.value = 0

      let error = await thrownPactError { try await run(pact, getUserWith(nil), counter: counter) }
      expectMixedStates(error, earlierHas: "with")
      #expect(counter.value == 1)
    }
  }

  // Delete with .resetOnFirstWrite if D2 removes the mode.
  @Test func mixedStatesThrowWithResetOnFirstWrite() async throws {
    try await withTemporaryDirectory { directory in
      let pact = makePact(directory, mode: .resetOnFirstWrite)
      let counter = RunCounter()
      try await run(pact, getUserWith("a user exists"), counter: counter)
      counter.value = 0

      let error = await thrownPactError { try await run(pact, getUserWith(nil), counter: counter) }
      expectMixedStates(error, earlierHas: "with")
      #expect(counter.value == 0)
      let written = try interactions(in: directory)
      #expect(written.count == 1)
      #expect(written.first?["providerStates"]?.items?.first?["name"]?.string == "a user exists")
    }
  }
}
