import Foundation
import PactFFI
import PactSwift
import Testing

private struct BodyFailure: Error {}

@Test(.timeLimit(.minutes(2))) func passingRunWritesTheFile() async throws {
  try await withTemporaryDirectory { directory in
    let reply = try await makePact(directory).run(getUser) { server in
      try await call(server, "/users/1")
    }
    #expect(reply.status == 200)

    let pact = try readPact(at: directory.appending(path: "web-users.json"))
    #expect(pact["consumer"]?["name"]?.string == "web")
    #expect(pact["provider"]?["name"]?.string == "users")
    #expect(pact["metadata"]?["pactSpecification"]?["version"]?.string == "3.0.0")
    #expect(pact["metadata"]?["pactSwift"]?["version"]?.string == PactSwiftVersion.current)
    #expect(pact.interactionDescriptions == ["get a user"])
  }
}

@Test(.timeLimit(.minutes(2))) func mismatchThrowsAndWritesNothing() async throws {
  try await withTemporaryDirectory { directory in
    let error = await thrownPactError {
      try await makePact(directory).run(getUser) { server in
        _ = try await call(server, "/other")
      }
    }
    guard case .verificationFailed(let failure)? = error, failure.bodyError == nil else {
      Issue.record("unexpected result \(String(describing: error))")
      return
    }
    let mismatches = failure.mismatches
    #expect(!mismatches.isEmpty)
    #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path))
  }
}

@Test(.timeLimit(.minutes(2))) func missingRequestThrows() async throws {
  try await withTemporaryDirectory { directory in
    let error = await thrownPactError {
      try await makePact(directory).run(getUser) { _ in }
    }
    guard case .verificationFailed(let failure)? = error, failure.bodyError == nil else {
      Issue.record("unexpected result \(String(describing: error))")
      return
    }
    let mismatches = failure.mismatches
    #expect(mismatches.contains { $0.kind == .missingRequest })
    #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path))
  }
}

@Test(.timeLimit(.minutes(2))) func bodyErrorAfterAWrongRequestIsVerificationFailed() async throws {
  try await withTemporaryDirectory { directory in
    let error = await thrownPactError {
      try await makePact(directory).run(getUser) { server in
        let reply = try await call(server, "/unknown")
        if reply.status == 500 { throw BodyFailure() }
      }
    }
    guard case .verificationFailed(let failure)? = error else {
      Issue.record("unexpected result \(String(describing: error))")
      return
    }
    let mismatches = failure.mismatches
    let bodyError = failure.bodyError
    #expect(bodyError is BodyFailure)
    #expect(mismatches.contains { $0.kind == .requestNotFound })
    #expect(mismatches.contains { $0.kind == .missingRequest })  // the missing requests are carried too
    #expect(error?.description.hasPrefix("the mock server did not receive the expected requests:\n") == true)
    #expect(error?.description.hasSuffix("\nThen the test body threw: BodyFailure()") == true)
    #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path))
  }
}

@Test(.timeLimit(.minutes(2))) func failedRunDoesNotLeakIntoTheNextRun() async throws {
  try await withTemporaryDirectory { directory in
    let failing = Interaction("failing")
      .withRequest(method: .get, path: "/failing")
      .willRespondWith(status: 200)
    let passing = Interaction("passing")
      .withRequest(method: .get, path: "/passing")
      .willRespondWith(status: 200)
    let pact = makePact(directory)

    let error = await thrownPactError {
      try await pact.run(failing) { _ in }
    }
    guard case .verificationFailed? = error else {
      Issue.record("unexpected result \(String(describing: error))")
      return
    }
    try await pact.run(passing) { server in
      _ = try await call(server, "/passing")
    }
    let written = try readPact(at: directory.appending(path: "web-users.json"))
    #expect(written.interactionDescriptions == ["passing"])
  }
}

@Test(.timeLimit(.minutes(2))) func returnsTheBodyResult() async throws {
  try await withTemporaryDirectory { directory in
    let answer = try await makePact(directory).run(getUser) { server in
      _ = try await call(server, "/users/1")
      return 42
    }
    #expect(answer == 42)
  }
}

@MainActor private final class MainActorCounter {
  var value = 0
}

@MainActor @Test(.timeLimit(.minutes(2))) func mainActorBody() async throws {
  // No closure in between: the body is the only closure that has to run on the main actor.
  let directory = FileManager.default.temporaryDirectory
    .appending(path: "pactswift-\(UUID().uuidString)", directoryHint: .isDirectory)
  defer { try? FileManager.default.removeItem(at: directory) }
  let counter = MainActorCounter()
  try await makePact(directory).run(getUser) { server in
    MainActor.assertIsolated("the body runs on the main actor")
    _ = try await call(server, "/users/1")
    counter.value += 1
  }
  #expect(counter.value == 1)
}

private final class RunCounter {
  var value = 0
}

@Test(.timeLimit(.minutes(2))) func nonSendableCapture() async throws {
  try await withTemporaryDirectory { directory in
    let counter = RunCounter()
    try await makePact(directory).run(getUser) { server in
      _ = try await call(server, "/users/1")
      counter.value += 1
    }
    #expect(counter.value == 1)
  }
}

private func failingRun() async throws {
  try await withTemporaryDirectory { directory in
    try await makePact(directory).run(getUser) { _ in }
  }
}

@Test(.timeLimit(.minutes(2))) func failureIsThrownToTheTest() async {
  await #expect {
    try await failingRun()
  } throws: { error in
    guard case PactError.verificationFailed(let failure) = error, failure.bodyError == nil else { return false }
    return !failure.mismatches.isEmpty
  }
}

@Test(.timeLimit(.minutes(2))) func emptyRunRejected() async throws {
  try await withTemporaryDirectory { directory in
    let none: [Interaction] = []
    let error = await thrownPactError { try await makePact(directory).run(none) { _ in } }
    guard case .invalidPact(let failure)? = error else {
      Issue.record("unexpected result \(String(describing: error))")
      return
    }
    let reason = failure.reason
    #expect(reason == "run needs at least one interaction")
  }
}

@Test(.timeLimit(.minutes(2))) func duplicateDescriptionsRejected() async throws {
  try await withTemporaryDirectory { directory in
    let error = await thrownPactError {
      try await makePact(directory).run(getUser, getUser) { _ in }
    }
    guard case .invalidInteraction(let failure)? = error else {
      Issue.record("unexpected result \(String(describing: error))")
      return
    }
    let description = failure.interactionDescription
    let reason = failure.reason
    #expect(description == "get a user")
    #expect(reason == "appears twice in this run")
  }
}

@Test(.timeLimit(.minutes(2))) func nulInConsumerIsInvalidPact() async throws {
  try await withTemporaryDirectory { directory in
    let error = await thrownPactError {
      try await makePact(directory, consumer: "we\0b").run(getUser) { _ in }
    }
    guard case .invalidPact(let failure)? = error else {
      Issue.record("unexpected result \(String(describing: error))")
      return
    }
    let reason = failure.reason
    #expect(reason == "the consumer name contains a NUL character")
  }
}

@Test(.timeLimit(.minutes(2))) func nulRegexIsRejectedBeforeTheCore() async throws {
  try await withTemporaryDirectory { directory in
    let nul = Interaction("nul regex")
      .withRequest(method: .get, path: "/x")
      .willRespondWith(status: 200, body: ["code": .randomString(regex: #"[\x00-\x1F]"#, example: "a")])
    let error = await thrownPactError {
      try await makePact(directory).run(nul) { _ in }
    }
    guard case .invalidInteraction(let failure)? = error else {
      Issue.record("unexpected result \(String(describing: error))")
      return
    }
    let description = failure.interactionDescription
    let reason = failure.reason
    #expect(description == "nul regex")
    #expect(
      reason
        == #"response body: randomString(regex:example:): the pattern '[\x00-\x1F]' can produce a NUL character, which would abort the Pact core"#
    )
  }
}

@Test(.timeLimit(.minutes(2))) func controlCharacterInResponseHeaderIsRejectedBeforeAnyServerStarts() async throws {
  try await withTemporaryDirectory { directory in
    let bad = Interaction("bad header")
      .withRequest(method: .get, path: "/x")
      .willRespondWith(status: 200, headers: ["X-Bad": "a\r\nb"])
    let ran = RunCounter()
    let error = await thrownPactError {
      try await makePact(directory).run(bad) { _ in ran.value += 1 }
    }
    guard case .invalidInteraction(let failure)? = error else {
      Issue.record("unexpected result \(String(describing: error))")
      return
    }
    let description = failure.interactionDescription
    let reason = failure.reason
    #expect(description == "bad header")
    #expect(reason.hasPrefix("response header 'X-Bad' contains the control character U+000D"))
    #expect(ran.value == 0)
    #expect(!FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path))
  }
}

// `run` checks every interaction before it starts a server; what is observable here is that the body never runs
// and nothing is written.
@Test(.timeLimit(.minutes(2))) func invalidInteractionRunsNoBodyAndWritesNothing() async throws {
  try await withTemporaryDirectory { directory in
    let noResponse = Interaction("no response").withRequest(method: .get, path: "/x")
    let ran = RunCounter()
    let error = await thrownPactError {
      try await makePact(directory).run(noResponse) { _ in ran.value += 1 }
    }
    guard case .invalidInteraction(let failure)? = error else {
      Issue.record("unexpected result \(String(describing: error))")
      return
    }
    let reason = failure.reason
    #expect(reason == "has no response")
    #expect(ran.value == 0)
    let entries = try FileManager.default.contentsOfDirectory(atPath: directory.path)
    #expect(entries.isEmpty)
  }
}

@Test(.timeLimit(.minutes(2))) func createsAMissingDirectory() async throws {
  try await withTemporaryDirectory { directory in
    let missing = directory.appending(path: "a/b", directoryHint: .isDirectory)
    try await makePact(missing).run(getUser) { server in
      _ = try await call(server, "/users/1")
    }
    #expect(FileManager.default.fileExists(atPath: missing.appending(path: "web-users.json").path))
  }
}

@Test(.timeLimit(.minutes(2))) func directoryIsARegularFile() async throws {
  try await withTemporaryDirectory { directory in
    let file = directory.appending(path: "not-a-directory")
    try Data("x".utf8).write(to: file)
    let error = await thrownPactError {
      try await makePact(file).run(getUser) { server in
        _ = try await call(server, "/users/1")
      }
    }
    guard case .pactFileWriteFailed(let failure)? = error else {
      Issue.record("unexpected result \(String(describing: error))")
      return
    }
    #expect(failure.code == nil)
    #expect(failure.path == file.path + "/web-users.json")
  }
}

@Test(.timeLimit(.minutes(2))) func pactPathIsADirectory() async throws {
  try await withTemporaryDirectory { directory in
    try FileManager.default.createDirectory(
      at: directory.appending(path: "web-users.json", directoryHint: .isDirectory),
      withIntermediateDirectories: true
    )
    let error = await thrownPactError {
      try await makePact(directory).run(getUser) { server in
        _ = try await call(server, "/users/1")
      }
    }
    guard case .pactFileWriteFailed(let failure)? = error else {
      Issue.record("unexpected result \(String(describing: error))")
      return
    }
    #expect(failure.code == 2)
  }
}

@Test(.timeLimit(.minutes(2))) func servesOverHTTPS() async throws {
  try await withTemporaryDirectory { directory in
    let scheme = try await makePact(directory, transport: .https).run(getUser) { server in
      let reply = try await call(server, "/users/1")
      #expect(reply.status == 200)
      #expect(server.transport == .https)
      return server.baseURL.scheme
    }
    #expect(scheme == "https")
    #expect(FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path))
  }
}
