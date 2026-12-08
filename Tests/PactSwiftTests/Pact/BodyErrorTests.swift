import Foundation
import PactSwift
import Testing
import os

/// An error from the test body that carries a value, so the test can tell that the same error came back.
private struct Marker: Error, Equatable { let token: Int }

/// The kinds of the issues that a known-issue scope saw, in order. The matcher runs on whatever thread records an
/// issue, so the list is behind a lock.
private final class IssueKinds: Sendable {
  private let state = OSAllocatedUnfairLock<[String]>(initialState: [])

  /// Records the kind of `issue` and accepts it as known.
  func record(_ issue: Issue) -> Bool {
    let kind: String
    if case .expectationFailed = issue.kind {
      kind = "expectationFailed"
    } else if case .errorCaught(let error) = issue.kind {
      kind = error is PactError ? "errorCaught(PactError)" : "errorCaught"
    } else {
      kind = "other"
    }
    state.withLock { $0.append(kind) }
    return true
  }

  var all: [String] { state.withLock { $0 } }
}

private func written(_ directory: URL) -> Bool {
  pactFileExists(in: directory, consumer: "web", provider: "users")
}

@Suite("Errors thrown by the test body", .timeLimit(.minutes(2)))
struct BodyErrorTests {
  @Test func bodyErrorIsRethrownUnchanged() async throws {
    try await withTemporaryDirectory { directory in
      let error = await thrownError {
        try await makePact(directory).run(getUser) { server in
          _ = try await call(server, "/users/1")
          throw Marker(token: 7)
        }
      }
      #expect(error as? Marker == Marker(token: 7))
      #expect(!written(directory))
    }
  }

  @Test func bodyErrorBeforeAnyRequestIsRethrownUnchanged() async throws {
    try await withTemporaryDirectory { directory in
      // Only missing-request was seen, which does not count.
      let error = await thrownError {
        try await makePact(directory).run(getUser) { _ in
          throw Marker(token: 8)
        }
      }
      #expect(error as? Marker == Marker(token: 8))
      #expect(!written(directory))
    }
  }

  @Test func expectThrowsSeesTheBodyError() async throws {
    try await withTemporaryDirectory { directory in
      await #expect(throws: Marker.self) {
        try await makePact(directory).run(getUser) { server in
          _ = try await call(server, "/users/1")
          throw Marker(token: 9)
        }
      }
      #expect(!written(directory))
    }
  }

  @Test func cancellationErrorFromTheBodyIsPlain() async throws {
    try await withTemporaryDirectory { directory in
      let error = await thrownError {
        try await makePact(directory).run(getUser) { server in
          _ = try await call(server, "/users/1")
          throw CancellationError()
        }
      }
      #expect(error is CancellationError, "unexpected error \(String(describing: error))")
      #expect(!written(directory))
    }
  }

  @Test(arguments: [true, false])
  func requireInTheBodyRecordsOneIssue(afterRequest: Bool) async throws {
    let kinds = IssueKinds()
    try await withKnownIssue("a failed #require inside the body is the only issue") {
      try await withTemporaryDirectory { directory in
        do {
          try await makePact(directory).run(getUser) { server in
            if afterRequest { _ = try await call(server, "/users/1") }
            let missing: Int? = nil
            _ = try #require(missing)
          }
        } catch {
          #expect(!written(directory))
          throw error  // the error must still reach withKnownIssue
        }
      }
    } matching: { issue in
      kinds.record(issue)
    }
    #expect(kinds.all == ["expectationFailed"])
  }

  @Test func expectThrowsSeesVerificationFailedAfterAWrongRequest() async throws {
    try await withTemporaryDirectory { directory in
      await #expect {
        try await makePact(directory).run(getUser) { server in
          let reply = try await call(server, "/unknown")
          if reply.status == 500 { throw Marker(token: 1) }
        }
      } throws: { error in
        guard case PactError.verificationFailed(let failure) = error, let bodyError = failure.bodyError else { return false }
        return bodyError as? Marker == Marker(token: 1) && failure.mismatches.contains { $0.kind == .requestNotFound }
      }
      #expect(!written(directory))
    }
  }

  @Test func requireAfterAWrongRequestReportsBoth() async throws {
    let kinds = IssueKinds()
    try await withKnownIssue("a failed #require after a wrong request is reported with the verification failure") {
      try await withTemporaryDirectory { directory in
        do {
          try await makePact(directory).run(getUser) { server in
            _ = try await call(server, "/unknown")
            _ = try #require(nil as Int?)
          }
        } catch {
          #expect(!written(directory))
          throw error  // the error must still reach withKnownIssue
        }
      }
    } matching: { issue in
      kinds.record(issue)
    }
    #expect(kinds.all == ["expectationFailed", "errorCaught(PactError)"])
  }

  @Test func wrongQueryIsARequestMismatch() async throws {
    try await withTemporaryDirectory { directory in
      // Method and path match, so the core records request-mismatch with a query mismatch.
      let error = await thrownError {
        try await makePact(directory).run(getUser) { server in
          let reply = try await call(server, "/users/1?unexpected=1")
          if reply.status == 500 { throw Marker(token: 2) }
        }
      }
      guard case .verificationFailed(let failure)? = error as? PactError else {
        Issue.record("expected verificationFailed, got \(String(describing: error))")
        return
      }
      let mismatches = failure.mismatches
      let bodyError = failure.bodyError
      #expect(bodyError as? Marker == Marker(token: 2))
      #expect(mismatches.contains { $0.kind == .requestMismatch })
      #expect(!written(directory))
    }
  }

  @Test func matchedThenWrongRequestIsVerificationFailed() async throws {
    try await withTemporaryDirectory { directory in
      let error = await thrownError {
        try await makePact(directory).run(getUser) { server in
          _ = try await call(server, "/users/1")
          _ = try await call(server, "/unknown")
          throw Marker(token: 3)
        }
      }
      guard case .verificationFailed(let failure)? = error as? PactError else {
        Issue.record("expected verificationFailed, got \(String(describing: error))")
        return
      }
      let mismatches = failure.mismatches
      let bodyError = failure.bodyError
      #expect(bodyError as? Marker == Marker(token: 3))
      #expect(mismatches.contains { $0.kind == .requestNotFound })
      // The matched interaction is no longer missing.
      #expect(!mismatches.contains { $0.kind == .missingRequest })
      #expect(!written(directory))
    }
  }

  @Test func cancellationAfterAWrongRequestIsVerificationFailed() async throws {
    try await withTemporaryDirectory { directory in
      let error = await thrownError {
        try await makePact(directory).run(getUser) { server in
          _ = try await call(server, "/unknown")
          throw CancellationError()
        }
      }
      guard case .verificationFailed(let failure)? = error as? PactError else {
        Issue.record("expected verificationFailed, got \(String(describing: error))")
        return
      }
      let bodyError = failure.bodyError
      #expect(bodyError is CancellationError)
      #expect(!written(directory))
    }
  }
}
