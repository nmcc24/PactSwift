import Foundation
import Testing

@testable import PactFFI

struct UsageTrackingCase: Sendable, CustomTestStringConvertible {
  let environment: [String: String]
  let shouldDisable: Bool
  var testDescription: String { "\(describe(environment)) gives \(shouldDisable)" }
}

struct NeedsWriteCase: Sendable, CustomTestStringConvertible {
  let environment: [String: String]
  let needsWrite: Bool
  var testDescription: String { "\(describe(environment)) needs a write: \(needsWrite)" }
}

/// A rendering that does not depend on the dictionary's key order.
private func describe(_ environment: [String: String]) -> String {
  environment.sorted { $0.key < $1.key }.map { "\($0.key)=\"\($0.value)\"" }.joined(separator: " ")
}

private let needsWriteCases: [NeedsWriteCase] = [
  NeedsWriteCase(environment: [:], needsWrite: true),
  NeedsWriteCase(environment: ["PACT_DO_NOT_TRACK": ""], needsWrite: true),
  NeedsWriteCase(environment: ["PACT_DO_NOT_TRACK": "", "pact_do_not_track": "true"], needsWrite: true),
  NeedsWriteCase(environment: ["PACT_DO_NOT_TRACK": "1"], needsWrite: true),
  NeedsWriteCase(environment: ["PACT_DO_NOT_TRACK": "true"], needsWrite: false),
  NeedsWriteCase(environment: ["pact_do_not_track": "true"], needsWrite: false),
  NeedsWriteCase(environment: ["PACT_DO_NOT_TRACK": "false", "pact_do_not_track": "true"], needsWrite: false),
  NeedsWriteCase(environment: ["PACT_DO_NOT_TRACK": "false"], needsWrite: false),
  NeedsWriteCase(environment: ["pact_do_not_track": "false"], needsWrite: false),
]

private let usageTrackingCases: [UsageTrackingCase] = [
  UsageTrackingCase(environment: [:], shouldDisable: true),
  UsageTrackingCase(environment: ["PACT_DO_NOT_TRACK": ""], shouldDisable: true),
  UsageTrackingCase(environment: ["PACT_DO_NOT_TRACK": "true"], shouldDisable: true),
  UsageTrackingCase(environment: ["PACT_DO_NOT_TRACK": "1"], shouldDisable: true),
  UsageTrackingCase(environment: ["PACT_DO_NOT_TRACK": "TRUE"], shouldDisable: true),
  UsageTrackingCase(environment: ["PACT_DO_NOT_TRACK": "false"], shouldDisable: false),
  UsageTrackingCase(environment: ["pact_do_not_track": "false"], shouldDisable: false),
  UsageTrackingCase(environment: ["pact_do_not_track": "true", "PACT_DO_NOT_TRACK": ""], shouldDisable: true),
  UsageTrackingCase(environment: ["pact_do_not_track": ""], shouldDisable: true),
  UsageTrackingCase(environment: ["PACT_DO_NOT_TRACK": "", "pact_do_not_track": "false"], shouldDisable: true),
]

@Suite("Usage tracking", .timeLimit(.minutes(2)))
struct UsageTrackingTests {
  @Test(arguments: usageTrackingCases)
  func shouldDisableFollowsTheCoreLookup(_ row: UsageTrackingCase) {
    #expect(UsageTracking.shouldDisable(environment: row.environment) == row.shouldDisable)
  }

  @Test(arguments: needsWriteCases)
  func needsWriteFollowsTheCoreLookup(_ row: NeedsWriteCase) {
    #expect(UsageTracking.needsWrite(environment: row.environment) == row.needsWrite)
  }

  @Test func bootstrapDecidesTracking() {
    PactLogging.bootstrap()
    let environment = ProcessInfo.processInfo.environment
    let decided = environment["PACT_DO_NOT_TRACK"] ?? environment["pact_do_not_track"]
    // "false" only when the runner opted in; otherwise PactSwift set "true".
    #expect(decided == "true" || decided == "false")
  }
}
