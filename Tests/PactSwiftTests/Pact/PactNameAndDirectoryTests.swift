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
  guard case .invalidPact(let failure)? = error else {
    Issue.record("unexpected result \(String(describing: error))", sourceLocation: sourceLocation)
    return nil
  }
  let reason = failure.reason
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
      #expect(reason == "the provider name contains a NUL character")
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
      #expect(
        reason == "the directory is relative to a base URL; pass an absolute file URL, such as base.appending(path:)")
      #expect(ran.value == 0)
      #expect(!FileManager.default.fileExists(atPath: "pacts"))
      try expectNothingWritten(in: directory)
    }
  }

  @Test func relativeFilePathURL() async throws {
    try await withTemporaryDirectory { directory in
      let ran = RunCounter()
      let reason = await invalidPactReason(makePact(URL(filePath: "pacts")), ran: ran)
      #expect(
        reason == "the directory is relative to a base URL; pass an absolute file URL, such as base.appending(path:)")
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
      #expect(reason == "the directory must be a file URL, but it has another scheme")
      #expect(ran.value == 0)
      try expectNothingWritten(in: directory)
    }
  }

  @Test func urlWithoutAScheme() async throws {
    try await withTemporaryDirectory { directory in
      let ran = RunCounter()
      let url = try #require(URL(string: "pacts"))
      let reason = await invalidPactReason(makePact(url), ran: ran)
      #expect(reason == "the directory must be a file URL, but it has no scheme")
      #expect(ran.value == 0)
      try expectNothingWritten(in: directory)
    }
  }

  @Test func fileNameOver255Bytes() async throws {
    try await withTemporaryDirectory { directory in
      let ran = RunCounter()
      let consumer = String(repeating: "a", count: 250)
      let reason = await invalidPactReason(makePact(directory, consumer: consumer, provider: "users"), ran: ran)
      #expect(reason == "the pact file name <consumer>-<provider>.json is longer than 255 bytes")
      #expect(ran.value == 0)
      try expectNothingWritten(in: directory)
    }
  }

  @Test func fileSchemeWithRelativePath() async throws {
    try await withTemporaryDirectory { directory in
      let ran = RunCounter()
      let url = try #require(URL(string: "file:pacts"))
      let reason = await invalidPactReason(makePact(url), ran: ran)
      #expect(reason == "the directory must be an absolute file URL, but its path is relative")
      #expect(ran.value == 0)
      #expect(!FileManager.default.fileExists(atPath: "pacts"))
      try expectNothingWritten(in: directory)
    }
  }

  @Test func fileURLWithoutAuthorityDoesNotRepeatCredentials() async throws {
    try await withTemporaryDirectory { directory in
      let ran = RunCounter()
      let url = try #require(URL(string: "file:user:secret@host/p"))
      let reason = await invalidPactReason(makePact(url), ran: ran)
      #expect(reason == "the directory must be an absolute file URL, but its path is relative")
      #expect(reason?.contains("secret") == false)
      #expect(ran.value == 0)
      try expectNothingWritten(in: directory)
    }
  }

  @Test(arguments: [
    ("file://user:secret@localhost/tmp/pacts", "the directory has user information or a port, which are not supported"),
    ("file://localhost:8080/tmp/pacts", "the directory has user information or a port, which are not supported"),
    (
      "file:///tmp/pacts?v=2",
      "the directory has a query or fragment, which the path does not include; "
        + "build the URL with URL(filePath:) so that '?' and '#' belong to the path"
    ),
    (
      "file:///tmp/pacts#1",
      "the directory has a query or fragment, which the path does not include; "
        + "build the URL with URL(filePath:) so that '?' and '#' belong to the path"
    ),
    (
      "file:///tmp/a%2Fb",
      "the directory has an encoded '/' or NUL in its path, which cannot be used as the URL spells it"
    ),
    (
      "file:///tmp/a%00b",
      "the directory has an encoded '/' or NUL in its path, which cannot be used as the URL spells it"
    ),
  ])
  func fileURLThatTheDirectoryWouldNotKeep(_ text: String, _ expected: String) async throws {
    try await withTemporaryDirectory { directory in
      let ran = RunCounter()
      let url = try #require(URL(string: text))
      let reason = await invalidPactReason(makePact(url), ran: ran)
      #expect(reason == expected)
      #expect(reason?.contains("secret") == false)
      #expect(ran.value == 0)
      try expectNothingWritten(in: directory)
    }
  }

  @Test func fileURLWithHost() async throws {
    try await withTemporaryDirectory { directory in
      let ran = RunCounter()
      let url = try #require(URL(string: "file://server/tmp/pacts"))
      let reason = await invalidPactReason(makePact(url), ran: ran)
      #expect(reason == "the directory has a host other than 'localhost', which is not supported")
      #expect(ran.value == 0)
      try expectNothingWritten(in: directory)
    }
  }

  // A '/' followed by a combining mark or a joiner is one Character, but still a path separator for the core.
  @Test func slashFollowedByACombiningMark() async throws {
    try await withTemporaryDirectory { directory in
      let ran = RunCounter()
      let reason = await invalidPactReason(makePact(directory, consumer: "../\u{301}x"), ran: ran)
      #expect(reason == "the consumer name contains '/', which would put the pact file in another directory")
      #expect(ran.value == 0)
      try expectNothingWritten(in: directory)
    }
  }

  @Test func slashFollowedByAZeroWidthJoiner() async throws {
    try await withTemporaryDirectory { directory in
      let ran = RunCounter()
      let reason = await invalidPactReason(makePact(directory, provider: "sub/\u{200D}x"), ran: ran)
      #expect(reason == "the provider name contains '/', which would put the pact file in another directory")
      #expect(ran.value == 0)
      try expectNothingWritten(in: directory)
    }
  }

  @Test func differentNamesForOneFileThrow() async throws {
    try await withTemporaryDirectory { directory in
      let first = RunCounter()
      try await makePact(directory, consumer: "a-b", provider: "c").run(getUser) { server in
        _ = try await call(server, "/users/1")
        first.value += 1
      }
      #expect(first.value == 1)

      let ran = RunCounter()
      let reason = await invalidPactReason(makePact(directory, consumer: "a", provider: "b-c"), ran: ran)
      #expect(reason?.hasPrefix("another test in this process already wrote the pact of consumer 'a-b' and provider 'c'") == true)
      #expect(ran.value == 0)
      #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["a-b-c.json"])
    }
  }

  // The early check skips a directory that does not exist; the write checks the names again once it exists.
  @Test func aCollisionIsStillCheckedAtTheWrite() async throws {
    try await withTemporaryDirectory { directory in
      try await makePact(directory, consumer: "a-b", provider: "c").run(getUser) { server in
        _ = try await call(server, "/users/1")
      }
      try FileManager.default.removeItem(at: directory)
      let ran = RunCounter()
      let error = await thrownPactError {
        try await makePact(directory, consumer: "a", provider: "b-c").run(getUser) { server in
          _ = try await call(server, "/users/1")
          ran.value += 1
        }
      }
      guard case .invalidPact(let failure)? = error else {
        Issue.record("unexpected result \(String(describing: error))")
        return
      }
      let reason = failure.reason
      #expect(reason.hasPrefix("another test in this process already wrote the pact of consumer 'a-b' and provider 'c'"))
      #expect(ran.value == 1)
      #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
    }
  }

  @Test func namesThatDifferOnlyInCaseThrow() async throws {
    try await withTemporaryDirectory { directory in
      try await makePact(directory, consumer: "Web").run(getUser) { server in
        _ = try await call(server, "/users/1")
      }
      let ran = RunCounter()
      let reason = await invalidPactReason(makePact(directory, consumer: "web"), ran: ran)
      #expect(reason?.hasPrefix("another test in this process already wrote the pact of consumer 'Web'") == true)
      #expect(ran.value == 0)
    }
  }

  @Test func theSameNamesAgainAreFine() async throws {
    try await withTemporaryDirectory { directory in
      for _ in 0..<2 {
        try await makePact(directory, consumer: "a-b", provider: "c").run(getUser) { server in
          _ = try await call(server, "/users/1")
        }
      }
      #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["a-b-c.json"])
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
