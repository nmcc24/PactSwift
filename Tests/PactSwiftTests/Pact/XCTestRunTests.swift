import Foundation
import PactSwift
import XCTest

/// The same runs under XCTest: a failure is a thrown error here too, and the library imports no test framework.
final class XCTestRunTests: XCTestCase {
  func testPassingRun() async throws {
    try await withTemporaryDirectory { directory in
      let reply = try await makePact(directory).run(getUser) { server in
        try await call(server, "/users/1")
      }
      XCTAssertEqual(reply.status, 200)
      XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path))
    }
  }

  func testMismatchIsThrown() async throws {
    try await withTemporaryDirectory { directory in
      do {
        try await makePact(directory).run(getUser) { server in
          _ = try await call(server, "/other")
        }
        XCTFail("the run should have thrown")
      } catch PactError.verificationFailed(let mismatches, nil) {
        XCTAssertFalse(mismatches.isEmpty)
      }
      XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appending(path: "web-users.json").path))
    }
  }
}
