public import Foundation
import PactFFI

extension ProviderVerifier {
  /// Why a verification did not pass. Every payload is a struct that may gain properties in a 2.x release;
  /// ``VerificationReport`` is the payload of `verificationFailed`.
  @nonexhaustive
  public enum VerificationError: Error, Sendable, CustomStringConvertible, LocalizedError {
    /// The options cannot be verified; nothing was sent to the provider.
    case invalidOptions(InvalidOptions)
    /// The core ran, and at least one interaction or pact source failed, or no interaction was verified.
    case verificationFailed(VerificationReport)
    /// The core's verifier failed in a way other than a failed verification.
    case coreFailure(CoreFailure)

    public var description: String {
      switch self {
      case .invalidOptions(let failure):
        return failure.description
      case .verificationFailed(let report):
        return Self.describe(report)
      case .coreFailure(let failure):
        return failure.description
      }
    }

    public var errorDescription: String? { description }

    /// Why the options cannot be verified. It may gain properties, and conformances such as `Equatable`, in a 2.x
    /// release. Only PactSwift creates one.
    public struct InvalidOptions: Sendable, CustomStringConvertible {
      /// What is wrong. No reason prints a URL or any part of one.
      public let reason: String

      package init(reason: String) {
        self.reason = reason
      }

      public var description: String { "invalid verification options: \(reason)" }
    }

    /// A failure of the Pact core's verifier. It may gain properties, and conformances such as `Equatable`, in a 2.x
    /// release. Only PactSwift creates one.
    public struct CoreFailure: Sendable, CustomStringConvertible {
      /// The code the Pact core returned, or nil when it returned none.
      public let code: Int32?
      /// The core's message, or the verifier's output when the core gave no message. For code 0 it is PactSwift's own
      /// text: the core returned success, but its report could not be read.
      public let message: String

      package init(code: Int32?, message: String) {
        self.code = code
        self.message = message
      }

      public var description: String {
        guard let code else { return "the Pact core's verifier failed: \(message)" }
        return "the Pact core's verifier failed (code \(code)): \(message)"
      }
    }

    /// A failure of the core call itself: unusable options come back as `invalidOptions`, everything else as a
    /// `coreFailure`.
    init(_ error: FFIError) {
      switch error {
      case .invalidCString, .tooManyValues:
        self = .invalidOptions(.init(reason: error.description))
      default:
        self = .coreFailure(CoreFailure(code: error.code, message: error.description))
      }
    }

    private static func describe(_ report: VerificationReport) -> String {
      let total = report.interactions.count
      let failed = report.interactions.filter { !$0.passed }
      let sources = report.sourceFailures
      var lines: [String] = []

      if !report.isDecoded {
        if report.output.isEmpty {
          return "provider verification failed and the Pact core returned no details; "
            + "see the Pact core log on stderr (PACT_LOG_LEVEL)"
        }
        lines.append("provider verification failed")
      } else if sources.isEmpty && total == 0 {
        lines.append("provider verification failed: the Pact core verified no interaction")
        lines.append(
          "Check that the pact sources hold pacts, that Provider(name:) is the provider name in the pacts "
            + "(a directory source verifies only that provider's pacts), and that the filter selects at least one "
            + "interaction.")
      } else if sources.isEmpty {
        lines.append("provider verification failed: \(failed.count) of \(total) interactions failed")
      } else {
        lines.append(
          "provider verification failed: \(failed.count) of \(total) interactions failed, "
            + "\(sources.count) pact source\(sources.count == 1 ? "" : "s") failed")
      }

      for interaction in failed {
        var line = "- "
        if let consumer = interaction.consumer { line += "\(consumer): " }
        line += interaction.description
        if !interaction.providerStates.isEmpty {
          line += " (given \(interaction.providerStates.joined(separator: ", ")))"
        }
        if !interaction.mismatches.isEmpty { line += ": \(interaction.mismatches.joined(separator: "; "))" }
        lines.append(line)
      }
      for failure in sources { lines.append("- \(failure)") }

      if !report.output.isEmpty {
        lines.append("")
        lines.append("Verifier output:")
        lines.append(report.output)
      }
      return lines.joined(separator: "\n")
    }
  }
}
