import Foundation
import PactSwift
import Testing

private final class RunCounter {
  var value = 0
}

/// The reason of the `invalidPact` that a run of `getUser` throws, whose body must never run.
private func invalidPactReason(
  _ pact: Pact,
  ran: RunCounter,
  sourceLocation: SourceLocation = #_sourceLocation
) async -> String? {
  let error = await thrownPactError {
    try await pact.run(getUser) { _ in ran.value += 1 }
  }
  guard case .invalidPact(let reason)? = error else {
    Issue.record("unexpected result \(String(describing: error))", sourceLocation: sourceLocation)
    return nil
  }
  return reason
}

private func expectNothingWritten(in directory: URL, sourceLocation: SourceLocation = #_sourceLocation) throws {
  #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty, sourceLocation: sourceLocation)
}

@Suite("Pact names and directory", .timeLimit(.minutes(2)))
struct PactNameAndDirectoryTests {
  @Test func slashInConsumer() async throws {
    try await withTemporaryDirectory { directory in
      let ran = RunCounter()
      let reason = await invalidPactReason(makePact(directory, consumer: "web/app"), ran: ran)
      #expect(reason == "the consumer name contains '/', which would put the pact file in another directory")
      #expect(ran.value == 0)
      try expectNothingWritten(in: directory)
    }
  }

  @Test func slashInProvider() async throws {
    try await withTemporaryDirectory { directory in
      let ran = RunCounter()
      let reason = await invalidPactReason(makePact(directory, provider: "../users"), ran: ran)
      #expect(reason == "the provider name contains '/', which would put the pact file in another directory")
      #expect(ran.value == 0)
      try expectNothingWritten(in: directory)
    }
  }

  @Test func nulInProvider() async throws {
    try await withTemporaryDirectory { directory in
      let ran = RunCounter()
      let reason = await invalidPactReason(makePact(directory, provider: "us\0ers"), ran: ran)
      #expect(reason == "provider contains a NUL character")
      #expect(ran.value == 0)
      try expectNothingWritten(in: directory)
    }
  }

  // The three relative-URL tests assert that no `pacts` exists in the working directory. That holds because the run
  // creates nothing, not because the working directory is clean.
  @Test func relativeFileURL() async throws {
    try await withTemporaryDirectory { directory in
      let ran = RunCounter()
      let relative = URL(fileURLWithPath: "pacts", isDirectory: true)
      let reason = await invalidPactReason(makePact(relative), ran: ran)
      #expect(reason?.hasPrefix("the directory must be an absolute file URL, got '") == true)
      #expect(reason?.contains("pacts") == true)
      #expect(ran.value == 0)
      #expect(!FileManager.default.fileExists(atPath: "pacts"))
      try expectNothingWritten(in: directory)
    }
  }

  @Test func relativeFilePathURL() async throws {
    try await withTemporaryDirectory { directory in
      let ran = RunCounter()
      let reason = await invalidPactReason(makePact(URL(filePath: "pacts")), ran: ran)
      #expect(reason?.hasPrefix("the directory must be an absolute file URL") == true)
      #expect(ran.value == 0)
      #expect(!FileManager.default.fileExists(atPath: "pacts"))
      try expectNothingWritten(in: directory)
    }
  }

  @Test func nonFileURL() async throws {
    try await withTemporaryDirectory { directory in
      let ran = RunCounter()
      let url = try #require(URL(string: "https://example.com/pacts"))
      let reason = await invalidPactReason(makePact(url), ran: ran)
      #expect(reason?.hasSuffix("got 'https://example.com/pacts'") == true)
      #expect(ran.value == 0)
      try expectNothingWritten(in: directory)
    }
  }

  @Test func fileSchemeWithRelativePath() async throws {
    try await withTemporaryDirectory { directory in
      let ran = RunCounter()
      let url = try #require(URL(string: "file:pacts"))
      let reason = await invalidPactReason(makePact(url), ran: ran)
      #expect(reason != nil)
      #expect(ran.value == 0)
      #expect(!FileManager.default.fileExists(atPath: "pacts"))
      try expectNothingWritten(in: directory)
    }
  }

  @Test func fileURLWithHost() async throws {
    try await withTemporaryDirectory { directory in
      let ran = RunCounter()
      let url = try #require(URL(string: "file://server/tmp/pacts"))
      let reason = await invalidPactReason(makePact(url), ran: ran)
      #expect(reason?.hasPrefix("the directory must be an absolute file URL") == true)
      #expect(ran.value == 0)
      try expectNothingWritten(in: directory)
    }
  }

  @Test func nulInDirectory() async throws {
    try await withTemporaryDirectory { directory in
      let ran = RunCounter()
      let url = try #require(URL(string: "file:///tmp/a%00b"))
      let reason = await invalidPactReason(makePact(url), ran: ran)
      #expect(reason == "the directory contains a NUL character")
      #expect(ran.value == 0)
      try expectNothingWritten(in: directory)
    }
  }

  @Test func dotsAndBackslashesStayInTheDirectory() async throws {
    try await withTemporaryDirectory { directory in
      try await makePact(directory, consumer: "..", provider: #"a\b"#).run(getUser) { server in
        _ = try await call(server, "/users/1")
      }
      #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == [#"..-a\b.json"#])
    }
  }
}
