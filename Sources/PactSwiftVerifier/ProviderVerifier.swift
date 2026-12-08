package import PactFFI

/// Verifies a provider against pacts. Every failure is thrown at the caller's `try await`: the library records no
/// test issue itself, so it reports the same way under XCTest and Swift Testing.
public struct ProviderVerifier: Sendable {
  /// Creates a verifier. It holds no state: each call of ``verify(options:)`` is a separate verification.
  public init() {}

  /// Runs the verification and returns its report.
  ///
  /// The verification runs on an executor of its own, never on the caller's thread or Swift's cooperative
  /// pool, and does not hold up mock servers in the same process. It cannot be interrupted: a task cancelled
  /// before the run starts throws ``VerificationError/cancelled``; a run that has started finishes, each provider
  /// request bounded by the options' `requestTimeout`. A test-framework time limit fails the test but does not stop
  /// the core.
  ///
  /// A run that verifies no interaction fails: an empty directory, a directory with no pact for
  /// `Provider(name:)`, or a filter that selects nothing throws ``VerificationError/verificationFailed(_:)``.
  ///
  /// The Pact core also prints the verifier's text to the process's standard output, so it appears in the test
  /// log as well as in the report. With several verifications at once, their texts interleave there.
  ///
  /// - Parameter options: What to verify, and how to reach the provider.
  /// - Returns: The report of a passed run: the core returned 0, and its JSON report shows at least one verified
  ///   interaction. With pending pacts, the report can hold failed interactions whose `pending` is true.
  /// - Throws: ``VerificationError`` when the options are invalid, a `.files` or `.directories` source holds a pact that needs a
  ///   plugin and `allowPlugins` is false, a verification fails, the core fails or returns
  ///   success with a report that PactSwift cannot read, or the task was cancelled before the run started.
  @discardableResult
  public func verify(options: Options) async throws(VerificationError) -> VerificationReport {
    let plan = try options.plan()
    try options.refusePluginPacts()
    guard !Task.isCancelled else { throw .cancelled }

    let outcome: VerifierOutcome
    do throws(FFIError) {
      outcome = try await VerifierExecutor().execute(
        plan, application: "PactSwift", version: PactSwiftVersion.current)
    } catch {
      throw VerificationError(error)
    }
    return try Self.verdict(outcome)
  }

  /// What a run's outcome means: the report of a passed run, or the error that `verify` throws. Package, so that
  /// tests can feed it outcomes.
  package static func verdict(_ outcome: VerifierOutcome) throws(VerificationError) -> VerificationReport {
    let report = VerificationReport(outcome)

    switch outcome.code {
    case 0:
      // Without a readable report PactSwift cannot tell whether any interaction was verified, so this fails closed.
      guard report.isDecoded else {
        throw .coreFailure(
          .init(
            code: 0,
            message: "the Pact core returned success, but its JSON report could not be read, so PactSwift cannot "
              + "confirm that any interaction was verified"
              + (report.output.isEmpty ? "" : "; the verifier's output follows:\n" + report.output)))
      }
      // The core returns 0 for an empty directory, for a directory with no pact for the provider's name, and when
      // a filter selects nothing. Such a run is not `passed`, so it is a failure here.
      if report.passed { return report }
      throw .verificationFailed(report)
    case 1:
      // The core catches a panic and returns the same code as a failed verification, with the panic's text as its
      // last error.
      if let message = outcome.coreMessage { throw .coreFailure(.init(code: 1, message: message)) }
      throw .verificationFailed(report)
    default:
      // Code 2: the core's verification call itself returned an error, for example a plugin failure. The core
      // writes "Verification execution failed: ..." into the output then.
      let message =
        outcome.coreMessage
        ?? (report.output.isEmpty ? "pactffi_verifier_execute returned \(outcome.code)" : report.output)
      throw .coreFailure(.init(code: outcome.code, message: message))
    }
  }
}
