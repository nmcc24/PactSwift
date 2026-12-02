import Foundation
import Testing

struct NoSuchDay: Error {}

/// Noon of a calendar day in the current time zone, so that the day text does not depend on the zone.
func localNoon(_ year: Int, _ month: Int, _ day: Int) throws -> Date {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = .current
  guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) else {
    Issue.record("\(year)-\(month)-\(day) is not a calendar day")
    throw NoSuchDay()
  }
  return date
}
