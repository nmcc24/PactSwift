import Foundation
import PactFFI
import PactSwift
import Testing

private enum RunEnding: CaseIterable, Sendable {
  case passes, bodyThrows, verificationFails, writeFails
}

/// What the body saw of its server.
private final class Seen {
  var port: UInt16?
  var fallbackCleanupsBefore = 0
}

private func runEnding(_ ending: RunEnding, pact: Pact, seen: Seen) async throws {
  try await pact.run(getUser) { server in
    seen.port = server.port
    seen.fallbackCleanupsBefore = await RunningServer.fallbackCleanupCount(port: server.port)
    switch ending {
    case .passes, .writeFails: _ = try await call(server, "/users/1")
    case .bodyThrows: throw URLError(.badURL)
    case .verificationFails: break
    }
  }
}

@Suite struct CoreExecutorRunTests {
  /// Whatever ends a run, `run` itself stopped the server: the core no longer knows the port, and the fallback in
  /// `deinit`, which would have run ahead of the probe, did not run.
  @Test(arguments: RunEnding.allCases)
  fileprivate func everyRunEndingRemovesTheServer(_ ending: RunEnding) async throws {
    try await withTemporaryDirectory { directory in
      let target: URL
      if ending == .writeFails {
        target = directory.appending(path: "not-a-directory")
        try Data("x".utf8).write(to: target)
      } else {
        target = directory
      }
      let pact = makePact(target)
      let seen = Seen()
      if ending == .passes {
        try await runEnding(ending, pact: pact, seen: seen)
      } else {
        let error = await thrownPactError { try await runEnding(ending, pact: pact, seen: seen) }
        #expect(error != nil)
      }
      let port = try #require(seen.port, "the body never ran")
      let registered = await RunningServer.isRegistered(port: port)
      let fallbackCleanups = await RunningServer.fallbackCleanupCount(port: port)
      #expect(!registered, "the core still knows the mock server after the run")
      #expect(fallbackCleanups == seen.fallbackCleanupsBefore, "the server was dropped, not shut down")
    }
  }
}
