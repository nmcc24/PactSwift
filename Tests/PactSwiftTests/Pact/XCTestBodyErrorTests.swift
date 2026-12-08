import Foundation
import PactSwift
import XCTest

/// An error thrown by the test body reaches XCTest unchanged, so XCTest can report it its own way.
final class XCTestBodyErrorTests: XCTestCase {
  override func setUp() {
    super.setUp()
    // Applies when test timeouts are enabled, as in the simulator CI step; `swift test` has no such option.
    executionTimeAllowance = 120
  }

  func testSkipAfterAMatchedRequestReachesXCTest() async throws {
    try await withTemporaryDirectory { directory in
      do {
        try await makePact(directory).run(getUser) { server in
          _ = try await call(server, "/users/1")
          throw XCTSkip("skipped inside the body")
        }
        XCTFail("the run should have thrown")
      } catch is XCTSkip {
        // XCTest reports this error as a skip when it reaches the test method (checked on the Mac).
      } catch {
        XCTFail("expected the body's XCTSkip, got \(error)")
      }
      XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path))
    }
  }

  /// After a wrong request the skip is not lost: it comes back as the `bodyError` of `verificationFailed`, which
  /// XCTest reports as a failure (checked on the Mac).
  func testSkipAfterAWrongRequestIsVerificationFailed() async throws {
    try await withTemporaryDirectory { directory in
      do {
        try await makePact(directory).run(getUser) { server in
          _ = try await call(server, "/unknown")
          throw XCTSkip("skipped inside the body")
        }
        XCTFail("the run should have thrown")
      } catch PactError.verificationFailed(let failure) where failure.bodyError != nil {
        XCTAssertTrue(failure.bodyError is XCTSkip)
        XCTAssertTrue(failure.mismatches.contains { $0.kind == .requestNotFound })
      } catch {
        XCTFail("expected verificationFailed carrying the XCTSkip, got \(error)")
      }
      XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path))
    }
  }

  func testSkipBeforeAnyRequestReachesXCTest() async throws {
    try await withTemporaryDirectory { directory in
      do {
        // Only missing-request was seen, which does not count.
        try await makePact(directory).run(getUser) { _ in
          throw XCTSkip("skipped inside the body")
        }
        XCTFail("the run should have thrown")
      } catch is XCTSkip {
        // XCTest reports this error as a skip when it reaches the test method (checked on the Mac).
      } catch {
        XCTFail("expected the body's XCTSkip, got \(error)")
      }
      XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path))
    }
  }
}
