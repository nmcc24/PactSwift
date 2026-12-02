import Foundation
import PactSwift
import Testing
import XCTest

final class S3XC: XCTestCase {
  func test1_XCTSkip() async throws {
    try await pact("xc1").run(ok) { s in _ = try await get(s, "/ok"); throw XCTSkip("skip from the body") }
  }
  func test2_XCTUnwrap() async throws {
    try await pact("xc2").run(ok) { s in _ = try await get(s, "/ok"); _ = try XCTUnwrap(nil as Int?, "unwrap in body") }
  }
  func test3_CancellationError() async throws {
    try await pact("xc3").run(ok) { s in _ = try await get(s, "/ok"); throw CancellationError() }
  }
  func test4_MismatchThenDecodingError() async throws {
    try await pact("xc4").run(user) { s in try await mismatchThenDecode(s) }
  }
  func test5_TestCancelFromXCTest() async throws {
    try await pact("xc5").run(ok) { s in _ = try await get(s, "/ok"); try Test.cancel("Test.cancel from XCTest body") }
  }
  func test6_CatchBodyError() async throws {
    do {
      try await pact("xc6").run(ok) { s in _ = try await get(s, "/ok"); throw BodyError() }
      XCTFail("no throw")
    } catch is BodyError {
      print("S3 xc6 [\(shape())]: caught BodyError unchanged")
    } catch let e as PactError {
      print("S3 xc6 [\(shape())]: caught PactError: \(e)")
    }
  }
}
