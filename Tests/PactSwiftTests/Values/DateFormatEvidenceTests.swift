import Foundation
import PactFFI
import PactSwift
import Testing

/// Checks PactSwift's date format table against the Pact core, row by row, with the owner's probe data in
/// `DateFormatCases.swift`.
///
/// Limits: one instant, one locale (`en_US_POSIX`), and generated values in the runner's zone. The core reads
/// offset hours only up to 11, so on a machine at +12:00 or more (for example Pacific/Auckland in summer) the
/// generated `Z`, `X` and `x` values fail the core's own matcher and those rows go red. That is a known core limit,
/// not flakiness; never skip the rows. Hosted runners are UTC. Quoting, separators,
/// digits, brackets and the empty format are covered by the invalid-argument unit rows, not by the core. Crashing
/// rows are never run in process.
@Suite("Date format evidence", .serialized, .timeLimit(.minutes(2)))
struct DateFormatEvidenceTests {
  @Test(arguments: DateFormatCases.all)
  func rowMatchesTheProbe(_ row: DateFormatCase) throws {
    switch row.expected {
    case .supported:
      #expect(throws: Never.self, "PactSwift should accept \(row)") {
        try DateFormatPattern.validate(row.pattern, kind: row.kind, constructor: "evidence")
      }
      let plusOne = try #require(TimeZone(secondsFromGMT: 3600))
      for (name, zone) in [("UTC", TimeZone.gmt), ("+01:00", plusOne)] {
        let failing = coreFailures(row, zone: zone)
        let all = failing.core + failing.foundation
        #expect(all.isEmpty, "\(row) in \(name) failed: \(all.joined(separator: "; "))")
      }

    case .rejectedCoreFails:
      expectRejected(row)
      let plusOne = try #require(TimeZone(secondsFromGMT: 3600))
      let failing = coreFailures(row, zone: plusOne)
      // One of the core's own checks must fail. A Foundation parse-back failure alone does not prove the core rejects it.
      #expect(
        !failing.core.isEmpty,
        "\(row) passed every check in the core: a newer core accepts more, so the table can be widened")

    case .rejectedNotRun:
      expectRejected(row)
    }
  }

  @Test(arguments: DateFormatKind.allCases)
  func tableRejectsEverythingElse(kind: DateFormatKind) {
    var accepted = Set<String>()
    for row in DateFormatCases.supported where row.kind == kind && isSingleRun(row.pattern) {
      accepted.insert(row.pattern)
    }
    for letter in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ" {
      for width in 1...6 {
        let pattern = String(repeating: letter, count: width)
        let isAccepted = (try? DateFormatPattern.validate(pattern, kind: kind, constructor: "coverage")) != nil
        #expect(isAccepted == accepted.contains(pattern), "\(kind) \(pattern): accepted \(isAccepted)")
      }
    }
  }

  @Test func quotedTextReachesTheCore() {
    let outcome = DateFormatProbe.check(
      kind: "timestamp", format: "yyyy-MM-dd'T'HH:mm", example: "2026-03-05T06:08",
      baseISO8601: DateFormatCases.probeInstant)
    #expect(outcome.parsed, "the core did not parse a format with quoted text: \(outcome)")
    #expect(outcome.exampleMatches)
  }

  // MARK: Helpers

  private func isSingleRun(_ pattern: String) -> Bool {
    guard let first = pattern.first, first.isASCII, first.isLetter else { return false }
    return pattern.allSatisfy { $0 == first }
  }

  private func expectRejected(_ row: DateFormatCase) {
    let error = #expect(throws: IntegrationJSONError.self) {
      try DateFormatPattern.validate(row.pattern, kind: row.kind, constructor: "evidence")
    }
    guard case .invalidArgument(let message)? = error else {
      Issue.record("\(row) should be an invalid argument, got \(String(describing: error))")
      return
    }
    let run = row.offending ?? row.pattern
    #expect(message.contains("\"\(run)\""), "\(row): the message should quote \(run): \(message)")
    if row.offending == nil, isSingleRun(row.pattern) {
      #expect(message.contains("width \(row.pattern.count)"), "\(row): the message should name the width: \(message)")
    }
  }

  /// The checks that fail for a row, with the example written in `zone`: the core's own checks, and the Foundation
  /// parse-back. Both empty means the core round-trips it.
  private func coreFailures(_ row: DateFormatCase, zone: TimeZone) -> (core: [String], foundation: [String]) {
    let instant = Self.probeDate
    let example = exampleFormatter(row.pattern, timeZone: zone).string(from: instant)
    let outcome = DateFormatProbe.check(
      kind: row.kind.rawValue, format: row.pattern, example: example,
      baseISO8601: row.base ?? DateFormatCases.probeInstant)
    var core: [String] = []
    var foundation: [String] = []
    if !outcome.parsed { core.append("the core did not accept the rule and generator") }
    if !outcome.exampleMatches { core.append("the core's matcher rejected the example \"\(example)\"") }
    if let generated = outcome.generated {
      if !outcome.generatedMatches { core.append("the core's matcher rejected its own value \"\(generated)\"") }
      if exampleFormatter(row.pattern, timeZone: .current).date(from: generated) == nil {
        foundation.append("Foundation could not read the generated value \"\(generated)\"")
      }
    } else {
      core.append("the core generated no value")
    }
    return (core, foundation)
  }

  private static let probeDate: Date = {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return formatter.date(from: DateFormatCases.probeInstant) ?? Date(timeIntervalSince1970: 1_772_690_889.123)
  }()
}
