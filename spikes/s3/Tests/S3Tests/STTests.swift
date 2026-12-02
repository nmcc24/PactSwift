import Foundation
import PactSwift
import Testing
import XCTest

@Suite struct S3ST {
  @Test func st1_XCTSkip() async throws {
    try await pact("st1").run(ok) { s in _ = try await get(s, "/ok"); throw XCTSkip("skip from the body") }
  }
  @Test func st2_require() async throws {
    try await pact("st2").run(ok) { s in _ = try await get(s, "/ok"); let x: Int? = nil; _ = try #require(x) }
  }
  @Test func st3_TestCancel() async throws {
    try await pact("st3").run(ok) { s in _ = try await get(s, "/ok"); try Test.cancel("cancel from the body") }
  }
  @Test func st4_CancellationError() async throws {
    try await pact("st4").run(ok) { s in _ = try await get(s, "/ok"); throw CancellationError() }
  }
  @Test func st5_expectThrowsBodyError() async throws {
    await #expect(throws: BodyError.self) {
      try await pact("st5").run(ok) { s in _ = try await get(s, "/ok"); throw BodyError() }
    }
  }
  @Test func st6_expectThrowsPactError() async throws {
    await #expect(throws: PactError.self) {
      try await pact("st6").run(ok) { s in _ = try await get(s, "/ok"); throw BodyError() }
    }
  }
  @Test func st7_MismatchThenDecodingError() async throws {
    try await pact("st7").run(user) { s in try await mismatchThenDecode(s) }
  }
  @Test func st8_expectThrowsDecodingErrorAfterMismatch() async throws {
    await #expect(throws: DecodingError.self) {
      try await pact("st8").run(user) { s in try await mismatchThenDecode(s) }
    }
  }
}
