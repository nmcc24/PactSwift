public import Foundation
package import PactFFI

/// What can go wrong when a pact is built, run and written. Every failure is thrown to the caller of
/// `Pact.run`: the library never records an issue by itself, so it reports the same way under XCTest and
/// Swift Testing. An error thrown by the test body is not wrapped: `run` rethrows it unchanged, or carries it in
/// ``verificationFailed(mismatches:bodyError:)`` when the mock server had received a wrong request first.
///
/// This enum may gain cases in a 2.x release: a `switch` over it outside PactSwift needs `@unknown default`. The
/// payloads ``StartFailure`` and ``WriteFailure`` may gain properties in a 2.x release; the other cases' values are
/// fixed.
@nonexhaustive
public enum PactError: Error, Sendable, CustomStringConvertible, LocalizedError {
  /// The consumer or provider name, or the directory, is not usable, two different pairs of names give one pact
  /// file name, or the run has no interactions.
  case invalidPact(reason: String)
  /// An interaction failed validation or encoding, the core refused it, its description was reused, or one pact
  /// file would get it both with and without provider states.
  case invalidInteraction(description: String, reason: String)
  /// The mock server did not start. ``StartFailure`` has the Pact core's code and what is known about the cause.
  case serverStartFailed(StartFailure)
  /// The mock server did not get every expected request, or got others. `bodyError` is what the test body threw
  /// after the mock server had received a request that no interaction expects or that did not match; it is nil when
  /// the body returned. `mismatches` includes the expected requests that never arrived.
  case verificationFailed(mismatches: [Mismatch], bodyError: (any Error)?)
  /// The pact file was not written. ``WriteFailure`` has the file and the cause.
  case pactFileWriteFailed(WriteFailure)
  /// The Pact core broke its own contract.
  case coreFailure(message: String)

  static let logHint = "see the Pact core log on stderr (PACT_LOG_LEVEL)"

  public var description: String {
    switch self {
    case .invalidPact(let reason):
      "invalid pact: \(reason)"
    case .invalidInteraction(let description, let reason):
      "invalid interaction '\(description)': \(reason)"
    case .serverStartFailed(let failure):
      failure.description
    case .verificationFailed(let mismatches, let bodyError):
      Self.verificationText(mismatches) + (bodyError.map { "\nThen the test body threw: \($0)" } ?? "")
    case .pactFileWriteFailed(let failure):
      failure.description
    case .coreFailure(let message):
      "the Pact core failed: \(message)"
    }
  }

  public var errorDescription: String? { description }

  private static func verificationText(_ mismatches: [Mismatch]) -> String {
    if mismatches.isEmpty {
      "the mock server reports that not all requests matched, but returned no mismatch details"
    } else {
      "the mock server did not receive the expected requests:\n" + mismatches.map(\.description).joined(separator: "\n")
    }
  }
}

// The mappings of `FFIError` and `IntegrationJSONError`. They are package, so tests call them directly.
extension PactError {
  /// From `PactHandle.init`.
  package init(handleFailure error: FFIError) {
    switch error {
    case .invalidCString(let argument):
      self = .invalidPact(reason: "\(argument) contains a NUL character")
    case .pactRejected:
      self = .invalidPact(reason: error.description)
    default:
      self = .coreFailure(message: error.description)
    }
  }

  /// From `PactHandle.add`.
  package init(addFailure error: FFIError, description: String) {
    switch error {
    case .invalidCString(let argument):
      self = .invalidInteraction(description: description, reason: "\(argument) contains a NUL character")
    // The case already names the interaction, so the reason leaves it out.
    case .interactionRejected(let function, _, let message):
      self = .invalidInteraction(description: description, reason: "\(function) failed: \(message)")
    case .invalidProviderStateParameters(_, let message):
      self = .invalidInteraction(description: description, reason: "provider state parameters are invalid: \(message)")
    default:
      self = .coreFailure(message: error.description)
    }
  }

  /// From `PactHandle.start`.
  package init(startFailure error: FFIError) {
    switch error {
    case .serverStartFailed(let code, _, let message, let coreReason):
      self = .serverStartFailed(StartFailure(code: code, message: message, coreReason: coreReason))
    default:
      self = .coreFailure(message: error.description)
    }
  }

  /// From `RunningServer.mismatches`.
  package init(mismatchFailure error: FFIError) {
    self = .coreFailure(message: error.description)
  }

  /// From `RunningServer.writePact`. `path` is the pact file.
  package init(writeFailure error: FFIError, path: String) {
    switch error {
    case .pactFileWriteFailed(let code, _, let message):
      self = .pactFileWriteFailed(WriteFailure(path: path, code: code, message: message))
    case .invalidCString:
      self = .pactFileWriteFailed(WriteFailure(path: path, code: nil, message: error.description))
    default:
      self = .coreFailure(message: error.description)
    }
  }

  /// From the encoding of one value. `location` names where it was, such as `request body`.
  package init(encodingFailure error: IntegrationJSONError, description: String, location: String) {
    let reason: String
    switch error {
    case .invalidArgument(let message), .notAParameterValue(let message):
      reason = "\(location): \(message)"
    case .nonFiniteNumber:
      reason = "\(location): a number is NaN or infinite"
    case .regexExampleNeedsCore(let pattern):
      reason = "\(location): no example for regex \(pattern): this example source has no Pact core"
    case .regexExampleUnavailable(let pattern, let detail):
      reason =
        "\(location): the Pact core could not generate an example for regex \(pattern) "
        + #"(it generates examples only for ASCII patterns without '.', \S, \W, \D or negated classes): "#
        + detail
    }
    self = .invalidInteraction(description: description, reason: reason)
  }
}
