import Foundation
import PactSwift
import Testing

struct DirectoryCase: Sendable, CustomTestStringConvertible {
  var name: String
  var explicit: URL?
  var environment: [String: String]
  var platform: PactDirectory.Platform
  var expected: String
  var testDescription: String { name }
}

private let explicitDirectory = URL(fileURLWithPath: "/explicit/pacts", isDirectory: true)

private let directoryCases: [DirectoryCase] = [
  DirectoryCase(
    name: "explicit wins over everything",
    explicit: explicitDirectory,
    environment: ["PACT_OUTPUT_DIR": "/env", "APP_SANDBOX_CONTAINER_ID": "x"],
    platform: .macOS,
    expected: "/explicit/pacts"
  ),
  DirectoryCase(
    name: "macOS sandboxed ignores PACT_OUTPUT_DIR",
    explicit: nil,
    environment: ["PACT_OUTPUT_DIR": "/env", "APP_SANDBOX_CONTAINER_ID": "x"],
    platform: .macOS,
    expected: "/home/me/Documents"
  ),
  DirectoryCase(
    name: "macOS PACT_OUTPUT_DIR",
    explicit: nil,
    environment: ["PACT_OUTPUT_DIR": "/env"],
    platform: .macOS,
    expected: "/env"
  ),
  DirectoryCase(
    name: "macOS default",
    explicit: nil,
    environment: [:],
    platform: .macOS,
    expected: "/home/me/Documents"
  ),
  DirectoryCase(
    name: "iOS PACT_OUTPUT_DIR",
    explicit: nil,
    environment: ["PACT_OUTPUT_DIR": "/env"],
    platform: .iOS,
    expected: "/env"
  ),
  DirectoryCase(
    name: "iOS default",
    explicit: nil,
    environment: [:],
    platform: .iOS,
    expected: "/tmp/pacts"
  ),
  DirectoryCase(
    name: "an empty variable is unset (macOS)",
    explicit: nil,
    environment: ["PACT_OUTPUT_DIR": ""],
    platform: .macOS,
    expected: "/home/me/Documents"
  ),
  DirectoryCase(
    name: "an empty variable is unset (iOS)",
    explicit: nil,
    environment: ["PACT_OUTPUT_DIR": ""],
    platform: .iOS,
    expected: "/tmp/pacts"
  ),
]

@Test(arguments: directoryCases)
func resolvesTheDirectory(testCase: DirectoryCase) {
  let resolved = PactDirectory.resolve(
    explicit: testCase.explicit,
    environment: testCase.environment,
    home: "/home/me",
    platform: testCase.platform
  )
  #expect(resolved.path == testCase.expected)
}
