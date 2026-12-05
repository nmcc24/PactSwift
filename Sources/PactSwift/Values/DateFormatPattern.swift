/// The Pact core generator that writes the format, which decides the letters the core can read and write.
package enum DateFormatKind: String, Sendable, CaseIterable {
  /// The core's `date` matcher and Date generator, which formats a date with no time of day.
  case date
  /// The core's `time` matcher and Time generator.
  case time
  /// The core's `timestamp` matcher and DateTime generator.
  case timestamp
}

/// Checks a date format before any example is written with it.
///
/// The Pact core reads and writes its own subset of the ICU date patterns. The subset below comes from probing
/// libpact_ffi 0.5.13 (the rows of Tests/PactSwiftTests/Values/DateFormatCases.swift). The bundled core is 0.5.14
/// with PactSwift's offset patch, and DateFormatEvidenceTests runs every row against it. A letter and width is
/// supported only when the core accepts the rule, the core's matcher accepts the Foundation example, the core's
/// generated value matches its own matcher, and Foundation reads that value back.
///
/// `Y`, `e` and `c` are excluded on other evidence, because the core's own checks pass for them. `Y`: `pact_models`
/// 1.3.18 `time_utils.rs` (`year_pattern` reads `y`, `Y` and `u` as one year token, and the generator writes it with
/// chrono's calendar year `%Y`), while Foundation writes `Y` as the week-based year. `e` and `c`: the core writes the
/// ISO weekday number (Monday is 1, Sunday is 7) and Foundation's `en_US_POSIX` numbers Sunday as 1, so they differ on
/// every day, and the core's matcher accepts any digit 1-7 (`time_utils.rs`: `day_of_week_pattern`, `day_of_week` and
/// the `%u` mapping). DateFormatEvidenceTests keeps both disagreements under test.
///
/// | Group | Letter | Widths | Formats |
/// |---|---|---|---|
/// | date | `G` | 1-3 | date, timestamp |
/// | date | `y` | 2, 4, 5 | date, timestamp |
/// | date | `u` | 4, 5 | date, timestamp |
/// | date | `M` | 1-4 | date, timestamp |
/// | date | `L` `d` | 1-2 | date, timestamp |
/// | date | `E` | 1-4 | date, timestamp |
/// | time | `a` | 1 | time, timestamp |
/// | time | `h` `H` `m` `s` | 1-2 | time, timestamp |
/// | time | `S` | 3 | time, timestamp |
/// | offset | `Z` | 1-3 (`+0100`) | time, timestamp |
/// | offset | `X` `x` | 3, 5 (`+01:00`) | time, timestamp |
///
/// Text inside single quotes is literal, with `''` as a quote. The letters `D`, `w`, `k` and `K` are left out: the
/// core fails on some dates or hours with them. `Y` (week-based year) is left out too: the core writes the calendar
/// year for it, so the example and the generated value differ in the last days of December. Use `y`. So are `e` and
/// `c` (weekday number): the core always writes a number counted from Monday, and Foundation counts from Sunday or
/// writes a name. Write the name with `E` or `EEEE`.
package enum DateFormatPattern {
  private enum Group: Sendable { case date, time, offset }

  private struct Letter: Sendable {
    var widths: Set<Int>
    var group: Group
  }

  private static let supported: [Character: Letter] = [
    "G": Letter(widths: [1, 2, 3], group: .date),
    "y": Letter(widths: [2, 4, 5], group: .date),
    "u": Letter(widths: [4, 5], group: .date),
    "M": Letter(widths: [1, 2, 3, 4], group: .date),
    "L": Letter(widths: [1, 2], group: .date),
    "d": Letter(widths: [1, 2], group: .date),
    "E": Letter(widths: [1, 2, 3, 4], group: .date),
    "a": Letter(widths: [1], group: .time),
    "h": Letter(widths: [1, 2], group: .time),
    "H": Letter(widths: [1, 2], group: .time),
    "m": Letter(widths: [1, 2], group: .time),
    "s": Letter(widths: [1, 2], group: .time),
    "S": Letter(widths: [3], group: .time),
    "Z": Letter(widths: [1, 2, 3], group: .offset),
    "X": Letter(widths: [3, 5], group: .offset),
    "x": Letter(widths: [3, 5], group: .offset),
  ]

  /// Letters the probe passed at its one instant but the core fails on some dates (`D`, `w`) or hours (`k`, `K`).
  private static let failsOnSomeInstants: Set<Character> = ["D", "w", "k", "K"]

  private struct Differing: Sendable {
    var group: Group
    var reason: String
  }

  /// Letters that the core reads and writes with a different meaning from Foundation's, with the reason and the
  /// letter to write instead. The core's own checks pass for them, so the probe cannot see the difference.
  private static let differsFromFoundation: [Character: Differing] = [
    "Y": Differing(
      group: .date, reason: "is the week-based year, which the Pact core writes as the calendar year; use y"),
    "e": Differing(group: .date, reason: weekday),
    "c": Differing(group: .date, reason: weekday),
  ]

  private static let weekday =
    "is the day of the week, which the Pact core always writes as a number counted from Monday, where Foundation "
    + "counts from Sunday or writes a name; use E or EEEE for the name"

  private static func allows(_ group: Group, in kind: DateFormatKind) -> Bool {
    switch (kind, group) {
    case (.timestamp, _): return true
    case (.date, .date): return true
    case (.time, .time), (.time, .offset): return true
    default: return false
    }
  }

  /// Throws `invalidArgument` that names the first run the Pact core cannot round-trip, with its letter and width.
  package static func validate(
    _ format: String,
    kind: DateFormatKind,
    constructor: String
  ) throws(IntegrationJSONError) {
    let scalars = Array(format.unicodeScalars)
    guard !scalars.isEmpty else { throw .invalidArgument("\(constructor): the format is empty") }

    var index = 0
    while index < scalars.count {
      let scalar = scalars[index]
      if scalar == "'" {
        index = try endOfQuote(scalars, from: index, format: format, constructor: constructor)
      } else if isASCIILetter(scalar) {
        var end = index
        while end < scalars.count && scalars[end] == scalar { end += 1 }
        try validateRun(Character(scalar), width: end - index, kind: kind, constructor: constructor)
        index = end
      } else if isASCIIDigit(scalar) || "{}[]".unicodeScalars.contains(scalar) {
        throw .invalidArgument(
          "\(constructor): \"\(Character(scalar))\" in \"\(format)\" is not allowed outside quotes; the Pact core reads it as part of the pattern")
      } else {
        index += 1
      }
    }
  }

  /// The index after the quoted text that starts at `start`. `''` is a literal quote.
  private static func endOfQuote(
    _ scalars: [Unicode.Scalar],
    from start: Int,
    format: String,
    constructor: String
  ) throws(IntegrationJSONError) -> Int {
    if start + 1 < scalars.count, scalars[start + 1] == "'" { return start + 2 }
    var index = start + 1
    while index < scalars.count {
      if scalars[index] == "'" {
        if index + 1 < scalars.count, scalars[index + 1] == "'" {
          index += 2
          continue
        }
        return index + 1
      }
      index += 1
    }
    throw .invalidArgument("\(constructor): the quote in \"\(format)\" is not closed")
  }

  private static func validateRun(
    _ letter: Character,
    width: Int,
    kind: DateFormatKind,
    constructor: String
  ) throws(IntegrationJSONError) {
    let run = String(repeating: letter, count: width)
    let name = "\(constructor): \"\(run)\" (letter \(letter), width \(width))"
    if failsOnSomeInstants.contains(letter) {
      throw .invalidArgument("\(name): letter \(letter) fails on some dates or hours in the Pact core")
    }
    if let differing = differsFromFoundation[letter] {
      guard allows(differing.group, in: kind) else {
        throw .invalidArgument("\(name): letter \(letter) cannot appear in a \(kind.rawValue) format")
      }
      throw .invalidArgument("\(name): letter \(letter) \(differing.reason)")
    }
    guard let entry = supported[letter] else {
      throw .invalidArgument("\(name): the Pact core does not support letter \(letter)")
    }
    guard allows(entry.group, in: kind) else {
      throw .invalidArgument("\(name): letter \(letter) cannot appear in a \(kind.rawValue) format")
    }
    guard entry.widths.contains(width) else {
      let widths = entry.widths.sorted().map(String.init).joined(separator: ", ")
      throw .invalidArgument(
        "\(name) is not supported in a \(kind.rawValue) format; supported widths of \(letter) here: \(widths)")
    }
  }

  private static func isASCIILetter(_ scalar: Unicode.Scalar) -> Bool {
    (scalar.value >= 0x41 && scalar.value <= 0x5A) || (scalar.value >= 0x61 && scalar.value <= 0x7A)
  }

  private static func isASCIIDigit(_ scalar: Unicode.Scalar) -> Bool {
    scalar.value >= 0x30 && scalar.value <= 0x39
  }
}
