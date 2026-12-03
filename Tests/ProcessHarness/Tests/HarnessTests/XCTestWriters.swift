import XCTest

final class XCTestWritersA: XCTestCase {
  override func setUp() {
    super.setUp()
    executionTimeAllowance = 120
  }

  func test1() async throws { try await Harness.write("xc-a-1") }
  func test2() async throws { try await Harness.write("xc-a-2") }
  func test3() async throws { try await Harness.write("xc-a-3") }
  func test4() async throws { try await Harness.write("xc-a-4") }
}

final class XCTestWritersB: XCTestCase {
  override func setUp() {
    super.setUp()
    executionTimeAllowance = 120
  }

  func test1() async throws { try await Harness.write("xc-b-1") }
  func test2() async throws { try await Harness.write("xc-b-2") }
  func test3() async throws { try await Harness.write("xc-b-3") }
  func test4() async throws { try await Harness.write("xc-b-4") }
}

final class XCTestWritersC: XCTestCase {
  override func setUp() {
    super.setUp()
    executionTimeAllowance = 120
  }

  func test1() async throws { try await Harness.write("xc-c-1") }
  func test2() async throws { try await Harness.write("xc-c-2") }
  func test3() async throws { try await Harness.write("xc-c-3") }
  func test4() async throws { try await Harness.write("xc-c-4") }
}

final class XCTestWritersD: XCTestCase {
  override func setUp() {
    super.setUp()
    executionTimeAllowance = 120
  }

  func test1() async throws { try await Harness.write("xc-d-1") }
  func test2() async throws { try await Harness.write("xc-d-2") }
  func test3() async throws { try await Harness.write("xc-d-3") }
  func test4() async throws { try await Harness.write("xc-d-4") }
}
