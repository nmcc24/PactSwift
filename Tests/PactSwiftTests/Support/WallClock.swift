import Foundation

/// Whether `text`, a time the Pact core formatted with `format` in `zone`, shows an instant in `window` moved by
/// `shift`, or nil when `text` does not follow `format`.
///
/// The core formats `Local::now()` in the process's zone. Parsed back in that zone, the text is ambiguous in the hour
/// a daylight-saving change repeats, and can come out an hour off. So the text is read as a plain wall-clock reading
/// (parsed in UTC) and compared with the window's ends as wall-clock readings, using every offset `zone` has at either
/// end, before and after the shift. That accepts the core adding `shift` to the instant or to the wall clock.
///
/// `precision` is the format's resolution in milliseconds, for example 60_000 for a format without seconds. Both ends
/// are cut to it, as the core's text is.
func wallClockText(
  _ text: String,
  format: String,
  in zone: TimeZone = .current,
  showsAnInstantIn window: ClosedRange<Date>,
  shiftedBy shift: TimeInterval = 0,
  precision: Int64
) -> Bool? {
  guard let reading = exampleFormatter(format, timeZone: .gmt).date(from: text) else { return nil }
  let readingMilliseconds = Int64((reading.timeIntervalSince1970 * 1000).rounded())
  let ends = [window.lowerBound, window.upperBound]
  let offsets = Set((ends + ends.map { $0.addingTimeInterval(shift) }).map { zone.secondsFromGMT(for: $0) })
  func wallClock(_ date: Date, offset: Int) -> Int64 {
    let milliseconds = Int64(((date.timeIntervalSince1970 + shift + Double(offset)) * 1000).rounded(.down))
    return milliseconds - milliseconds % precision
  }
  return offsets.contains { offset in
    (wallClock(window.lowerBound, offset: offset)...wallClock(window.upperBound, offset: offset))
      .contains(readingMilliseconds)
  }
}
