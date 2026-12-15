import Foundation

// The span of the statistics: the last days, weeks or months up to now, all of it, or chosen dates
enum TimeRange: Hashable {
  case last14Days
  case last8Weeks
  case last26Weeks
  case last12Months
  // Every year with entries
  case all
  // Whole days, from the start of the first to the end of the last
  case custom(DateInterval)

  static let presets: [TimeRange] = [.last14Days, .last8Weeks, .last26Weeks, .last12Months, .all]

  var label: String {
    switch self {
    case .last14Days: "14D"
    case .last8Weeks: "8W"
    case .last26Weeks: "26W"
    case .last12Months: "12M"
    case .all: "All"
    case .custom: "Custom"
    }
  }

  // The label spelled out, for menus
  var title: String {
    switch self {
    case .last14Days: "Last 14 Days"
    case .last8Weeks: "Last 8 Weeks"
    case .last26Weeks: "Last 26 Weeks"
    case .last12Months: "Last 12 Months"
    case .all: "All"
    case .custom: "Chosen Months"
    }
  }

  var isCustom: Bool {
    if case .custom = self { true } else { false }
  }

  // Ends with the current day, week, month or year; all years start with the year of the earliest entry
  func interval(now: Date = .now, earliest: Date?, calendar: Calendar = .current) -> DateInterval {
    func last(_ count: Int, _ component: Calendar.Component) -> DateInterval {
      let current = calendar.dateInterval(of: component, for: now) ?? DateInterval(start: now, duration: 0)
      let start = calendar.date(byAdding: component, value: 1 - count, to: current.start) ?? current.start
      return DateInterval(start: start, end: current.end)
    }
    switch self {
    case .last14Days:
      return last(14, .day)
    case .last8Weeks:
      return last(8, .weekOfYear)
    case .last26Weeks:
      return last(26, .weekOfYear)
    case .last12Months:
      return last(12, .month)
    case .all:
      let current = last(1, .year)
      let first = earliest.flatMap { calendar.dateInterval(of: .year, for: min($0, now))?.start }
      return DateInterval(start: min(first ?? current.start, current.start), end: current.end)
    case let .custom(interval):
      return interval
    }
  }

  // The calendar period of one bar; chosen dates get bars that keep their number readable
  func period(for interval: DateInterval) -> Calendar.Component {
    switch self {
    case .last14Days: return .day
    case .last8Weeks, .last26Weeks: return .weekOfYear
    case .last12Months: return .month
    case .all: return .year
    case .custom:
      let days = interval.duration / (24 * 60 * 60)
      if days <= 31 { return .day }
      if days <= 26 * 7 { return .weekOfYear }
      if days <= 3 * 366 { return .month }
      return .year
    }
  }

  // Completes "Experiences …" in the list's header
  func description(of interval: DateInterval, calendar: Calendar = .current) -> String {
    switch self {
    case .last14Days: return "in the last 14 days"
    case .last8Weeks: return "in the last 8 weeks"
    case .last26Weeks: return "in the last 26 weeks"
    case .last12Months: return "in the last 12 months"
    case .all: return "since \(calendar.component(.year, from: interval.start))"
    case .custom:
      // Whole months, as they are chosen, are named by month
      let isMonths = [interval.start, interval.end].allSatisfy { calendar.dateInterval(of: .month, for: $0)?.start == $0 }
      if isMonths {
        let lastMonth = calendar.date(byAdding: .month, value: -1, to: interval.end) ?? interval.end
        let format = Date.FormatStyle.dateTime.month(.abbreviated).year()
        if calendar.isDate(interval.start, equalTo: lastMonth, toGranularity: .month) {
          return "in \(interval.start.formatted(format))"
        }
        return "from \(interval.start.formatted(format)) to \(lastMonth.formatted(format))"
      }
      let lastDay = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
      let format = Date.FormatStyle.dateTime.day().month(.abbreviated).year()
      if calendar.isDate(interval.start, inSameDayAs: lastDay) {
        return "on \(interval.start.formatted(format))"
      }
      return "from \(interval.start.formatted(format)) to \(lastDay.formatted(format))"
    }
  }

  // Whole months from the month of the first date to the month of the last
  static func months(from first: Date, to last: Date, calendar: Calendar = .current) -> TimeRange {
    let start = calendar.dateInterval(of: .month, for: min(first, last))?.start ?? min(first, last)
    let end = calendar.dateInterval(of: .month, for: max(first, last))?.end ?? max(first, last)
    return .custom(DateInterval(start: start, end: end))
  }
}
