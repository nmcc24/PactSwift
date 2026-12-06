import Foundation
package import PactFFI

/// What a verification found.
public struct VerificationReport: Sendable, Hashable {
  /// The verifier's text output, without ANSI escape codes.
  public let output: String
  /// One entry per verified interaction, in the core's order. Empty when the core returned no JSON report.
  public let interactions: [InteractionResult]
  /// Pact sources that failed before any of their interactions ran, one line each as
  /// `<what failed>: <message>`, for example `Failed to load pact: No pacts found for provider …`.
  public let sourceFailures: [String]
  /// True when the core returned 0 and its JSON report decoded and shows at least one verified interaction. The core
  /// does not fail a run for a pending interaction (`PactBroker(includePending:)`, WIP pacts), so a passed report can
  /// hold interactions whose `passed` is false; their `pending` is true.
  public let passed: Bool
  /// Whether the core's JSON report decoded.
  let isDecoded: Bool

  /// The result of one interaction.
  public struct InteractionResult: Sendable, Hashable {
    /// The consumer's name, when the core reports one.
    public let consumer: String?
    /// The interaction's description.
    public let description: String
    /// The names of the provider states the interaction needs.
    public let providerStates: [String]
    /// Whether the interaction verified.
    public let passed: Bool
    /// Whether the core marks the interaction as pending (the `pending` flag of its report).
    public let pending: Bool
    /// One line per mismatch, or the error message, as the core wrote it. Empty when the interaction passed.
    public let mismatches: [String]
  }

  /// Builds the report from what the core returned. A JSON report that is missing or does not decode leaves
  /// `interactions` and `sourceFailures` empty and throws nothing: the output text still carries the details.
  package init(_ outcome: VerifierOutcome) {
    let decoded = outcome.json.flatMap(CoreReport.init(json:))
    let results = decoded?.interactionResults.map(InteractionResult.init) ?? []
    output = outcome.output ?? ""
    interactions = results
    sourceFailures = decoded.map(Self.failedSources(in:)) ?? []
    isDecoded = decoded != nil
    // The zero-interaction guard: a run that returns 0 without verifying an interaction has verified nothing, and a
    // report that cannot be read cannot show that it did.
    passed = outcome.code == 0 && decoded != nil && !results.isEmpty
  }

  private static func failedSources(in report: CoreReport) -> [String] {
    let failedSuffixes = report.interactionResults.filter { $0.result != "OK" }.map { " - " + $0.description }
    return report.errors.compactMap { error in
      if failedSuffixes.contains(where: { error.interaction.hasSuffix($0) }) { return nil }
      guard let mismatch = error.mismatch else { return error.interaction }
      return "\(error.interaction): \(mismatch.lines.joined(separator: "; "))"
    }
  }
}

extension VerificationReport.InteractionResult {
  fileprivate init(_ result: CoreInteraction) {
    consumer = result.consumer
    description = result.description
    providerStates = result.providerStates
    passed = result.result == "OK"
    pending = result.pending
    mismatches = result.mismatch?.lines ?? []
  }
}

// The core's JSON report. These types declare only what the report uses; `expected` and `actual` are left out on
// purpose, because they are numbers in a status mismatch and strings in a body mismatch.

private struct CoreReport: Decodable {
  let interactionResults: [CoreInteraction]
  let errors: [CoreError]

  private enum CodingKeys: String, CodingKey { case interactionResults, errors }

  init?(json: String) {
    guard let decoded = try? JSONDecoder().decode(CoreReport.self, from: Data(json.utf8)) else { return nil }
    self = decoded
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    interactionResults = try container.decode([CoreInteraction].self, forKey: .interactionResults)
    // One entry at a time: an error of a shape this code does not know is skipped and must not discard the
    // interaction results, which the zero-interaction guard depends on.
    errors = (try container.decodeIfPresent([Lossy<CoreError>].self, forKey: .errors) ?? []).compactMap { $0.value }
  }
}

private struct CoreInteraction: Decodable {
  let consumer: String?
  let description: String
  let providerStates: [String]
  let result: String
  let pending: Bool
  let mismatch: CoreMismatch?

  private enum CodingKeys: String, CodingKey {
    case consumer, description, providerStates, result, pending, mismatch
  }

  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    consumer = try container.decodeIfPresent(String.self, forKey: .consumer)
    description = try container.decode(String.self, forKey: .description)
    providerStates = try container.decodeIfPresent([String].self, forKey: .providerStates) ?? []
    result = try container.decode(String.self, forKey: .result)
    pending = try container.decodeIfPresent(Bool.self, forKey: .pending) ?? false
    // Lenient, as `errors` is: the details of a failed pending interaction, the one case where a run that returned 0
    // holds a mismatch, must not make a passing report unreadable, and so turn a passing run into a failure.
    mismatch = (try? container.decodeIfPresent(CoreMismatch.self, forKey: .mismatch)) ?? nil
  }
}

/// An element that decodes, or nil when it does not.
private struct Lossy<Value: Decodable>: Decodable {
  let value: Value?

  init(from decoder: any Decoder) throws {
    value = try? Value(from: decoder)
  }
}

private struct CoreError: Decodable {
  let interaction: String
  let mismatch: CoreMismatch?
}

private struct CoreMismatch: Decodable {
  let type: String
  let mismatches: [CoreMismatchEntry]?
  let message: String?

  /// One line per mismatch entry, or the message of an error.
  var lines: [String] {
    if let mismatches {
      return mismatches.map(\.line)
    }
    return [message ?? type]
  }
}

private struct CoreMismatchEntry: Decodable {
  let type: String
  let mismatch: String?
  let path: String?

  /// `<path> -> <mismatch>` when there is a path, as the core's own output writes it.
  var line: String {
    let text = mismatch ?? type
    guard let path else { return text }
    return "\(path) -> \(text)"
  }
}
