import PactSwift
import Testing  // CustomTestStringConvertible

enum DateFormatOutcome: Sendable, Hashable {
  /// All four probe checks pass; PactSwift accepts the format.
  case supported
  /// PactSwift rejects it, and the core fails at least one check (run in process).
  case rejectedCoreFails
  /// PactSwift rejects it, and it is not run through the core. The reason says why, such as "crashes the generator".
  case rejectedNotRun(String)
}

struct DateFormatCase: Sendable, Hashable, CustomTestStringConvertible {
  let kind: DateFormatKind
  let pattern: String
  let expected: DateFormatOutcome
  /// An RFC 3339 instant for the generator; nil is the probe's instant.
  var base: String? = nil
  /// The first run that PactSwift's validation names, for a pattern that is more than one run.
  var offending: String? = nil

  var testDescription: String { "\(kind) \(pattern)" }
}

/// A probe of libpact_ffi 0.5.13 on 2026-11-30, recorded here row by row.
/// DateFormatEvidenceTests runs every row against the bundled core (0.5.14 with the offset patch); a row that the
/// core now reads differently turns it red. Replace this file when the probe is run again. It is evidence: do not edit a row to make a
/// test pass.
enum DateFormatCases {
  static let all: [DateFormatCase] = supported + rejected

  /// The instant that the probe used, in its own zone.
  static let probeInstant = "2026-03-05T07:08:09.123+01:00"

  // MARK: Supported

  private static let dateRuns: [(letter: String, widths: [Int])] = [
    ("G", [1, 2, 3]), ("y", [2, 4, 5]), ("u", [4, 5]), ("M", [1, 2, 3, 4]),
    ("L", [1, 2]), ("d", [1, 2]), ("E", [1, 2, 3, 4]),
  ]

  private static let timeRuns: [(letter: String, widths: [Int])] = [
    ("a", [1]), ("h", [1, 2]), ("H", [1, 2]), ("m", [1, 2]), ("s", [1, 2]), ("S", [3]),
    ("Z", [1, 2, 3]), ("X", [3, 5]), ("x", [3, 5]),
  ]

  private static func runs(
    _ table: [(letter: String, widths: [Int])],
    at kinds: [DateFormatKind]
  ) -> [DateFormatCase] {
    var rows: [DateFormatCase] = []
    for entry in table {
      for width in entry.widths {
        for kind in kinds {
          rows.append(
            DateFormatCase(
              kind: kind, pattern: String(repeating: entry.letter, count: width), expected: .supported))
        }
      }
    }
    return rows
  }

  private static func formats(_ patterns: [String], at kinds: [DateFormatKind]) -> [DateFormatCase] {
    patterns.flatMap { pattern in
      kinds.map { DateFormatCase(kind: $0, pattern: pattern, expected: .supported) }
    }
  }

  static let supported: [DateFormatCase] = {
    let groups: [[DateFormatCase]] = [
      runs(dateRuns, at: [.date, .timestamp]),
      runs(timeRuns, at: [.time, .timestamp]),
      formats(["yyyy-MM-dd", "dd/MM/yyyy", "MM/dd/yyyy", "d MMMM yyyy", "yyyyMMdd"], at: [.date, .timestamp]),
      formats(["HH:mm:ss", "HH:mm", "h:mm a", "HH:mm:ssXXX"], at: [.time, .timestamp]),
      formats(
        [
          "yyyy-MM-dd'T'HH:mm:ssXXX", "yyyy-MM-dd'T'HH:mm:ss.SSSXXX", "yyyy-MM-dd'T'HH:mm:ssZ",
          "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", "EEE, dd MMM yyyy HH:mm:ss Z",
        ], at: [.timestamp]),
    ]
    return groups.flatMap { $0 }
  }()

  // MARK: Rejected

  private static func rejectedRows(
    _ patterns: [String],
    at kinds: [DateFormatKind],
    _ expected: DateFormatOutcome,
    base: String? = nil,
    offending: String? = nil
  ) -> [DateFormatCase] {
    patterns.flatMap { pattern in
      kinds.map { DateFormatCase(kind: $0, pattern: pattern, expected: expected, base: base, offending: offending) }
    }
  }

  /// Letters that fail on some dates, with a base at which the core's generated value fails in every time zone from
  /// -12:00 to +14:00. The core reads the base in the process's local zone.
  private static let dayOfYearBase = "2026-12-30T12:00:00+00:00"
  private static let weekOfYearBase = "2026-01-01T12:00:00+00:00"

  static let rejected: [DateFormatCase] = {
    let notRunKind = "outside the kind rule; not classified by the probe"
    let groups: [[DateFormatCase]] = [
      // Year: Foundation writes a single y as "2026", and the core reads one digit.
      rejectedRows(["y", "yyy", "Y", "YYY", "u", "uu", "uuu"], at: [.date], .rejectedCoreFails),
      // Week-based year. These rows are reclassified from the core's source, not from a new probe:
      // pact_models 1.3.18 time_utils.rs reads y, Y and u as one year token (`year_pattern`, lines 259-263) and
      // writes it with chrono's calendar year (`%y`/`%Y`, line 895), while Foundation writes YYYY as the week
      // year. The core passes its own checks at the probe instant, so these are not run as `rejectedCoreFails`;
      // DateFormatEvidenceTests.weekYearDisagreesAtTheYearEnd shows the disagreement.
      rejectedRows(
        ["YY", "YYYY", "YYYYY"], at: [.date, .timestamp],
        .rejectedNotRun("the core writes the calendar year for Y; Foundation writes the week-based year")),
      // Weekday number. Reclassified from Mac evidence (Xcode 27.2) and the core's source, not from the 2026-11-30
      // probe: the core writes the ISO weekday (Monday 1 to Sunday 7) and Foundation's en_US_POSIX writes Sunday 1 to
      // Saturday 7, so the two differ on every day, and the core's matcher accepts any digit 1-7, so all four probe
      // checks pass. Source: pact_models 1.3.18 time_utils.rs: `day_of_week_pattern` (lines 244-256) reads e and c as
      // one weekday token, `day_of_week` (510-520) reads one digit 1-7, and `to_chrono_pattern` (904) writes `%u`.
      rejectedRows(
        ["e", "c"], at: [.date, .timestamp],
        .rejectedNotRun("the core writes the ISO weekday number (Monday is 1); Foundation starts at Sunday")),
      // Widths the core does not read.
      rejectedRows(["MMMMM", "LLL", "EEEEE", "ee", "cc", "ddd", "DDDD", "www"], at: [.date], .rejectedCoreFails),
      rejectedRows(["aa", "hhh", "HHH", "kkk", "KKK", "mmm", "sss"], at: [.time], .rejectedCoreFails),
      // Fractions: the core always writes 3 digits.
      rejectedRows(["S", "SS"], at: [.time, .timestamp], .rejectedCoreFails),
      // Zones.
      rejectedRows(
        ["z", "zzzz", "v", "V", "VVVV", "O", "OOOO", "ZZZZ", "ZZZZZ", "X", "XX", "XXXX", "x", "xx", "xxxx"],
        at: [.time], .rejectedCoreFails),
      // Letters the core does not support.
      rejectedRows(
        ["Q", "q", "W", "F", "g", "A", "U", "r", "l", "j", "b", "B"], at: [.timestamp], .rejectedCoreFails),
      rejectedRows(["yyyy-MM-dd'T'HH:mm:ss.SSZ"], at: [.timestamp], .rejectedCoreFails, offending: "SS"),
      // Letters that fail on some dates.
      rejectedRows(["D", "DD", "DDD"], at: [.date, .timestamp], .rejectedCoreFails, base: dayOfYearBase),
      rejectedRows(
        ["yyyy-DDD"], at: [.date, .timestamp], .rejectedCoreFails, base: dayOfYearBase, offending: "DDD"),
      rejectedRows(["w", "ww"], at: [.date, .timestamp], .rejectedCoreFails, base: weekOfYearBase),
      rejectedRows(
        ["YYYY-'W'ww-e"], at: [.date, .timestamp], .rejectedCoreFails, base: weekOfYearBase, offending: "YYYY"),
      // Not run through the core.
      rejectedRows(["SSSS", "SSSSS"], at: [.time, .timestamp], .rejectedNotRun("crashes the generator")),
      rejectedRows(
        ["yyyy-MM-dd'T'HH:mm:ss.SSSSXXX"], at: [.timestamp], .rejectedNotRun("crashes the generator"),
        offending: "SSSS"),
      rejectedRows(
        ["a", "h", "HH", "k", "K", "mm", "ss", "SSS"], at: [.date],
        .rejectedNotRun("Date generator panics on time letters")),
      rejectedRows(
        ["yyyy-MM-dd HH:mm"], at: [.date], .rejectedNotRun("Date generator panics on time letters"),
        offending: "HH"),
      rejectedRows(["yyyy", "dd", "G", "MM"], at: [.time], .rejectedNotRun(notRunKind)),
      rejectedRows(["Z", "XXX"], at: [.date], .rejectedNotRun(notRunKind)),
      rejectedRows(["yyyyyy"], at: [.date], .rejectedNotRun("wider than the probe ran")),
      rejectedRows(["SSSSSS"], at: [.time], .rejectedNotRun("wider than the probe ran")),
      rejectedRows(
        ["k", "kk", "K", "KK"], at: [.time, .timestamp], .rejectedNotRun("fails only in some local hours")),
      rejectedRows(
        ["K:mm a"], at: [.time, .timestamp], .rejectedNotRun("fails only in some local hours"), offending: "K"),
    ]
    return groups.flatMap { $0 }
  }()
}
