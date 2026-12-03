import Testing

/// Swift Testing runs every suite in one process, apart from XCTest's processes (S2).
@Suite(.timeLimit(.minutes(2))) struct SwiftTestingWriters {
  @Test func writer1() async throws { try await Harness.write("st-1") }
  @Test func writer2() async throws { try await Harness.write("st-2") }
  @Test func writer3() async throws { try await Harness.write("st-3") }
  @Test func writer4() async throws { try await Harness.write("st-4") }
}
