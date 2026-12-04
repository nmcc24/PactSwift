import Foundation
import PactFFI
import PactSwift
import Testing

/// Checks PactSwift's date format table against the Pact core, row by row, with the probe data in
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

  /// Why `Y` is rejected: Foundation writes `YYYY` as the week-based year and the core writes the calendar year. They
  /// differ on 29 December 2026 and agree on 1 January 2027. At noon UTC on both dates every zone from -12:00 to
  /// +14:00 has the same calendar year and the same week-based year (the local day may be the next one, but the year
  /// does not change), so the test holds in any runner zone. The Foundation values assume `en_US_POSIX`'s rule: weeks
  /// start on Sunday and the first week holds 1 January. 30 December 2025 gives 2026 under that rule and under ISO
  /// rules, against the core's 2025. If a later core implements the week-based year, the differing cases go red and
  /// `Y` can be admitted.
  @Test(
    arguments: [
      ("2025-12-30T12:00:00+00:00", "2026", "2025"),
      ("2026-12-29T12:00:00+00:00", "2027", "2026"),
      ("2027-01-01T12:00:00+00:00", "2027", "2027"),
    ])
  func weekYearDisagreesAtTheYearEnd(instant: String, foundationWeekYear: String, coreYear: String) throws {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    let date = try #require(formatter.date(from: instant))
    let example = exampleFormatter("YYYY", timeZone: .gmt).string(from: date)
    #expect(example == foundationWeekYear, "Foundation's YYYY at \(instant)")

    let outcome = DateFormatProbe.check(kind: "date", format: "YYYY", example: example, baseISO8601: instant)
    let generated = try #require(outcome.generated, "the core generated no value for YYYY")
    #expect(generated == coreYear, "the core's YYYY at \(instant)")
  }

  /// Why `e` and `c` are rejected: the core writes the ISO weekday number (Monday is 1, Sunday is 7) and Foundation's
  /// `en_US_POSIX` writes Sunday as 1, so the two differ on every day, and the core's matcher accepts either digit.
  /// Both sides are worked out for the same local day: the example is written in the runner's zone, which is also
  /// the zone in which the core reads the base, so the test holds in any zone. If a later core numbers from Sunday,
  /// or its matcher tightens, this goes red and `e` and `c` can be admitted.
  @Test(
    arguments: [
      ("2026-03-05T12:00:00+00:00", "e"),  // Thursday in UTC: Foundation 5, core 4
      ("2026-03-07T12:00:00+00:00", "e"),  // Saturday: 7, 6
      ("2026-03-08T12:00:00+00:00", "e"),  // Sunday: 1, 7
      ("2026-03-09T12:00:00+00:00", "c"),  // Monday: 2, 1
      ("2026-03-08T12:00:00+00:00", "c"),  // Sunday: 1, 7
    ])
  func weekdayNumberDisagreesOnEveryDay(instant: String, letter: String) throws {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    let date = try #require(formatter.date(from: instant))
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    let sundayFirst = calendar.component(.weekday, from: date)  // Sunday 1 ... Saturday 7
    let isoWeekday = (sundayFirst + 5) % 7 + 1  // Monday 1 ... Sunday 7

    let example = exampleFormatter(letter, timeZone: .current).string(from: date)
    #expect(example == String(sundayFirst), "Foundation's \(letter) at \(instant)")
    #expect(sundayFirst != isoWeekday)

    let outcome = DateFormatProbe.check(kind: "date", format: letter, example: example, baseISO8601: instant)
    let generated = try #require(outcome.generated, "the core generated no value for \(letter)")
    #expect(generated == String(isoWeekday), "the core's \(letter) at \(instant)")
    // The probe is blind to the difference because the core's matcher accepts either digit.
    #expect(outcome.exampleMatches)
    #expect(outcome.generatedMatches)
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
