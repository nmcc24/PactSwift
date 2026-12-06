import Foundation
import Testing

@testable import PactFFI

private let startReasonCases: [(String, String?)] = [
  (
    "2026-12-06T10:00:00.000000Z ERROR pactswift.pact-core pact_ffi::mock_server: Failed to start mock server - Address already in use (os error 48)",
    "Address already in use (os error 48)"
  ),
  (
    "2026-12-06T10:00:00.000000Z ERROR pactswift.pact-core pact_ffi::mock_server: Failed to configure TLS for HTTPS mock server - bad key",
    "bad key"
  ),
  (
    "2026-12-06T10:00:00.000000Z ERROR pactswift.pact-core pact_ffi::mock_server: Failed to configure mock server transport 'grpc' - no driver",
    "'grpc' - no driver"
  ),
  ("2026-12-06T10:00:00.000000Z ERROR pactswift.pact-core pact_ffi::mock_server: something else went wrong", nil),
  ("", nil),
  (
    "ERROR a: Failed to start mock server - first reason\nERROR b: Failed to start mock server - last reason\n",
    "last reason"
  ),
  ("ERROR a: Failed to start mock server - ", nil),
]

@Test(.timeLimit(.minutes(2)), arguments: startReasonCases)
func startReasonRows(_ log: String, _ expected: String?) {
  #expect(CoreLog.startReason(in: log) == expected)
}

/// Synchronous on the core's executor, so that no start can drain between the steps.
@PactCoreActor @Test(.timeLimit(.minutes(2))) func drainGlobalReturnsAndEmptiesTheBuffer() {
  PactLogging.bootstrap()
  #expect(PactLogging.installation.applyStatus == 0)
  let marker = "pactswift-drain-\(UUID())"
  PactLogging.error(marker)
  let first = CoreLog.drainGlobal()
  let second = CoreLog.drainGlobal()
  #expect(first.contains(marker), "\(first)")
  #expect(!second.contains(marker), "\(second)")
}
