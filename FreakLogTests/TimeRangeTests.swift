import XCTest
@testable import FreakLog

final class TimeRangeTests: XCTestCase {
  private var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
    return calendar
  }

  private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day))!
  }

  func testChosenMonthsCoverWholeMonthsInEitherOrder() {
    let range = TimeRange.months(from: date(2026, 6, 20), to: date(2025, 3, 5), calendar: calendar)
    XCTAssertEqual(range.interval(earliest: nil, calendar: calendar), DateInterval(start: date(2025, 3, 1), end: date(2026, 7, 1)))
  }

  func testChosenMonthsAreDescribedByMonth() {
    let months = TimeRange.months(from: date(2025, 3, 1), to: date(2026, 6, 1), calendar: calendar)
    let interval = months.interval(earliest: nil, calendar: calendar)
    let format = Date.FormatStyle.dateTime.month(.abbreviated).year()
    let expected = "from \(date(2025, 3, 1).formatted(format)) to \(date(2026, 6, 1).formatted(format))"
    XCTAssertEqual(months.description(of: interval, calendar: calendar), expected)

    let one = TimeRange.months(from: date(2026, 2, 10), to: date(2026, 2, 10), calendar: calendar)
    XCTAssertEqual(
      one.description(of: one.interval(earliest: nil, calendar: calendar), calendar: calendar),
      "in \(date(2026, 2, 1).formatted(format))"
    )
  }
}
