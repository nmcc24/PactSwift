import Foundation
import Testing

/// The instants used below, as epoch seconds, so that no test parses a local time to build its input:
/// - 1793509820 is 2026-11-01T05:10:20Z, 01:10:20 EDT in New York;
/// - 1793513420 is 2026-11-01T06:10:20Z, 01:10:20 EST: the same wall clock an hour later (the repeated hour);
/// - 1793511020 is 2026-11-01T05:30:20Z, 01:30:20 EDT;
/// - 1772955020 is 2026-03-08T07:30:20Z, 03:30:20 EDT, just after the skipped hour;
/// - 1796126400 is 2026-12-01T12:00:00Z.
@Suite("WallClock", .timeLimit(.minutes(2))) struct WallClockTests {
  private let format = "yyyy-MM-dd HH:mm"

  private func newYork() throws -> TimeZone {
    try #require(TimeZone(identifier: "America/New_York"))
  }

  private func at(_ seconds: TimeInterval) -> ClosedRange<Date> {
    let date = Date(timeIntervalSince1970: seconds)
    return date...date
  }

  @Test func repeatedHourMatchesBothInstants() throws {
    let zone = try newYork()
    for seconds in [1_793_509_820.0, 1_793_513_420.0] {
      let shown = wallClockText(
        "2026-11-01 01:10", format: format, in: zone, showsAnInstantIn: at(seconds), precision: 60_000
      )
      #expect(shown == true)
    }
    let later = wallClockText(
      "2026-11-01 02:10", format: format, in: zone, showsAnInstantIn: at(1_793_513_420), precision: 60_000
    )
    #expect(later == false)
  }

  @Test func skippedHourIsNeverShown() throws {
    let zone = try newYork()
    let window = at(1_772_955_020)
    #expect(wallClockText("2026-03-08 03:30", format: format, in: zone, showsAnInstantIn: window, precision: 60_000) == true)
    #expect(wallClockText("2026-03-08 02:30", format: format, in: zone, showsAnInstantIn: window, precision: 60_000) == false)
  }

  @Test func shiftAcrossTheChangeAcceptsBothArithmetics() throws {
    let zone = try newYork()
    let window = at(1_793_511_020)
    func shown(_ text: String) -> Bool? {
      wallClockText(text, format: format, in: zone, showsAnInstantIn: window, shiftedBy: 3600, precision: 60_000)
    }
    #expect(shown("2026-11-01 01:30") == true)  // the instant plus one hour
    #expect(shown("2026-11-01 02:30") == true)  // the wall clock plus one hour
    #expect(shown("2026-11-01 03:30") == false)
  }

  @Test func millisecondsAreCut() {
    let date = Date(timeIntervalSince1970: 1_796_126_400.4567)
    let millisecondFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
    func shown(_ text: String) -> Bool? {
      wallClockText(text, format: millisecondFormat, in: .gmt, showsAnInstantIn: date...date, precision: 1)
    }
    #expect(shown("2026-12-01T12:00:00.456Z") == true)
    #expect(shown("2026-12-01T12:00:00.457Z") == false)
  }

  @Test func unparsableTextIsNil() {
    let shown = wallClockText(
      "not a date", format: format, in: .gmt, showsAnInstantIn: at(1_796_126_400), precision: 60_000
    )
    #expect(shown == nil)
  }
}
