public import Foundation
package import PactFFI

/// What can go wrong when a pact is built, run and written. Every failure is thrown to the caller of
/// `Pact.run`: the library never records an issue by itself, so it reports the same way under XCTest and
/// Swift Testing.
public enum PactError: Error, Sendable, CustomStringConvertible, LocalizedError {
  /// The consumer or provider name, or the directory, is not usable, two different pairs of names give one pact
  /// file name, or the run has no interactions.
  case invalidPact(reason: String)
  /// An interaction failed validation or encoding, the core refused it, its description was reused, or one pact
  /// file would get it both with and without provider states.
  case invalidInteraction(description: String, reason: String)
  case serverStartFailed(code: Int32, message: String)
  /// The mock server did not get every expected request, or got others.
  case verificationFailed(mismatches: [Mismatch])
  /// `code` is nil when the failure did not come from the Pact core.
  case pactFileWriteFailed(path: String, code: Int32?, message: String)
  /// The test body threw `error`. `mismatches` are what the mock server had seen by then.
  case body(any Error, mismatches: [Mismatch])
  /// The Pact core broke its own contract.
  case coreFailure(message: String)

  static let logHint = "see the Pact core log on stderr (PACT_LOG_LEVEL)"

  public var description: String {
    switch self {
    case .invalidPact(let reason):
      "invalid pact: \(reason)"
    case .invalidInteraction(let description, let reason):
      "invalid interaction '\(description)': \(reason)"
    case .serverStartFailed(let code, let message):
      "the mock server could not be started (code \(code)): \(message); \(Self.logHint)"
    case .verificationFailed(let mismatches):
      if mismatches.isEmpty {
        "the mock server reports that not all requests matched, but returned no mismatch details"
      } else {
        "the mock server did not receive the expected requests:\n"
          + mismatches.map(\.description).joined(separator: "\n")
      }
    case .pactFileWriteFailed(let path, let code, let message):
      if let code {
        "the pact file \(path) could not be written (code \(code)): \(message); \(Self.logHint)"
      } else {
        "the pact file \(path) could not be written: \(message)"
      }
    case .body(let error, let mismatches):
      if mismatches.isEmpty {
        "the test body threw: \(error)"
      } else {
        "the test body threw: \(error)\nThe mock server had seen:\n" + mismatches.map(\.description).joined(separator: "\n")
      }
    case .coreFailure(let message):
      "the Pact core failed: \(message)"
    }
  }

  public var errorDescription: String? { description }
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
    case .serverStartFailed(let code, _, let message):
      self = .serverStartFailed(code: code, message: message)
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
      self = .pactFileWriteFailed(path: path, code: code, message: message)
    case .invalidCString:
      self = .pactFileWriteFailed(path: path, code: nil, message: error.description)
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
    case .regexExampleUnavailable(let pattern):
      reason =
        "\(location): the Pact core could not generate an example for regex \(pattern); "
        + #"it generates examples only for ASCII patterns without '.', \S, \W, \D or negated classes, "#
        + "and PactSwift rejects patterns that can produce NUL, which would abort the core"
    }
    self = .invalidInteraction(description: description, reason: reason)
  }
}
