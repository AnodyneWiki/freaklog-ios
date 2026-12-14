import Charts
import SwiftUI

// A substance's total dose per day, week, month or year. The header sums up the periods on screen,
// so it stays readable while scrolling. Scrolling itself doesn't update the view: the header, average, height and
// bars follow once it settles, because redrawing the row on every frame made scrolling stutter.
struct DosageStatChart: View {
  let data: [DosagePoint]
  let resolution: DosageStatScreen.DosageResolution
  let substanceName: String
  let substanceColor: SubstanceColor
  let unit: String
  let isAverageShown: Bool

  // Dose per period start and the first period, computed once instead of on every scroll frame
  private let doses: [Date: Double]
  private let firstPeriod: Date?

  // Where the chart is scrolled to, written on every frame without updating the view
  @State private var scroll: ScrollPositionBox
  // The leading edge of the visible part once scrolling settled
  @State private var position: Date
  // The start of the tapped day, week, month or year, whose exact dose the header shows
  @State private var selection: Date?

  init(
    data: [DosagePoint],
    resolution: DosageStatScreen.DosageResolution,
    substanceName: String,
    substanceColor: SubstanceColor,
    unit: String,
    isAverageShown: Bool
  ) {
    self.data = data
    self.resolution = resolution
    self.substanceName = substanceName
    self.substanceColor = substanceColor
    self.unit = unit
    self.isAverageShown = isAverageShown
    doses = Dictionary(data.map { ($0.date, $0.dosage) }, uniquingKeysWith: +)
    firstPeriod = data.map(\.date).min().flatMap { Calendar.current.dateInterval(of: resolution.component, for: $0)?.start }
    let position = Self.latestPosition(of: data, resolution: resolution)
    _scroll = State(initialValue: ScrollPositionBox(position))
    _position = State(initialValue: position)
  }

  var body: some View {
    if data.isEmpty {
      Text("No \(PersistenceController.shared.displayName(for: substanceName)) ingestions")
        .foregroundStyle(.secondary)
    } else {
      let summary = visibleSummary
      VStack(alignment: .leading, spacing: 8) {
        header(summary)
        DosageBars(
          data: nearbyData,
          resolution: resolution,
          color: substanceColor.swiftUIColor,
          average: isAverageShown ? summary.average : nil,
          largestVisible: summary.largest,
          domain: domain,
          visibleLength: visibleLength,
          selection: selection,
          select: { date in
            let period = date.flatMap { Calendar.current.dateInterval(of: resolution.component, for: $0)?.start }
            withAnimation(.easeInOut(duration: 0.2)) {
              selection = period == selection ? nil : period
            }
          },
          scrollPosition: Binding { scroll.value } set: { scroll.update($0) }
        )
        .equatable()
        .frame(height: 240)
      }
      .onAppear {
        scroll.onSettle = { settled in
          withAnimation(.easeInOut(duration: 0.25)) { position = settled }
        }
      }
      .onChange(of: resolution) { _ in
        let latest = Self.latestPosition(of: data, resolution: resolution)
        scroll.value = latest
        position = latest
        selection = nil
      }
    }
  }

  @ViewBuilder
  private func header(_ summary: Summary) -> some View {
    if let selection {
      // Three lines like the summary, so the chart doesn't move
      VStack(alignment: .leading, spacing: 2) {
        Text(periodTitle(selection))
          .font(.caption)
          .foregroundStyle(.secondary)
        Text("\(valueText(doses[selection] ?? 0)) \(unit)")
          .font(.title2.bold())
        Text(isAverageShown ? "Average \(valueText(summary.average)) \(unit) per \(periodName)" : "Tap again to deselect")
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    } else {
      summaryHeader(summary)
    }
  }

  private func periodTitle(_ start: Date) -> String {
    switch resolution {
    case .day: start.formatted(.dateTime.weekday(.wide).day().month(.wide).year())
    case .week: "Week of \(start.formatted(.dateTime.day().month(.abbreviated).year()))"
    case .month: start.formatted(.dateTime.month(.wide).year())
    case .year: start.formatted(.dateTime.year())
    }
  }

  private func summaryHeader(_ summary: Summary) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(isAverageShown ? "Average per \(periodName)" : "Total")
        .font(.caption)
        .foregroundStyle(.secondary)
      Text("\(valueText(isAverageShown ? summary.average : summary.total)) \(unit)")
        .font(.title2.bold())
      if let range = summary.range {
        Text(range.formatted(rangeFormat))
          .font(.caption)
          .foregroundStyle(.secondary)
      }
    }
  }

  private struct Summary {
    var total: Double = 0
    var largest: Double = 0
    var periodCount = 0
    // From the first to the end of the last counted period
    var range: Range<Date>?

    var average: Double {
      periodCount > 0 ? total / Double(periodCount) : 0
    }
  }

  // The periods that start on screen, from the first dose up to the current period; empty periods count as 0
  private var visibleSummary: Summary {
    let calendar = Calendar.current
    let component = resolution.component
    guard let first = firstPeriod, let current = calendar.dateInterval(of: component, for: .now)?.start
    else { return Summary() }
    let visible: DateInterval
    if ChartScrolling.isAvailable {
      visible = DateInterval(start: position, duration: visibleLength)
    } else {
      visible = DateInterval(start: first, end: calendar.date(byAdding: component, value: 1, to: current) ?? current)
    }
    var summary = Summary()
    var periodStart = calendar.dateInterval(of: component, for: visible.start)?.start ?? visible.start
    // A period cut off at the edge still sets the height
    summary.largest = doses[periodStart] ?? 0
    if periodStart < visible.start {
      periodStart = calendar.date(byAdding: component, value: 1, to: periodStart) ?? visible.end
    }
    var firstCounted: Date?
    var lastCountedEnd: Date?
    while periodStart < visible.end, periodStart <= current {
      let next = calendar.date(byAdding: component, value: 1, to: periodStart) ?? visible.end
      if periodStart >= first {
        let dose = doses[periodStart] ?? 0
        summary.total += dose
        summary.largest = max(summary.largest, dose)
        summary.periodCount += 1
        firstCounted = firstCounted ?? periodStart
        lastCountedEnd = next
      }
      periodStart = next
    }
    if let firstCounted, let lastCountedEnd {
      // The range ends with the last counted period's final day
      let lastDay = calendar.date(byAdding: .second, value: -1, to: lastCountedEnd) ?? lastCountedEnd
      summary.range = firstCounted ..< max(lastDay, firstCounted)
    }
    return summary
  }

  // Ends with the latest period, or starts with the first when everything fits
  private static func latestPosition(of data: [DosagePoint], resolution: DosageStatScreen.DosageResolution) -> Date {
    let calendar = Calendar.current
    let component = resolution.component
    let lastDate = max(data.map(\.date).max() ?? .now, .now)
    let current = calendar.dateInterval(of: component, for: lastDate)?.start ?? lastDate
    // Counted in periods, so a change to daylight saving time doesn't shift it
    return calendar.date(byAdding: component, value: 1 - visiblePeriods(for: resolution), to: current) ?? current
  }

  private var visibleLength: TimeInterval {
    Self.visibleLength(for: resolution)
  }

  // Charts lays out every mark while scrolling, so a long history of daily bars stutters. The chart gets the bars of
  // four screens on each side of the visible one, enough for a fling before the next settle.
  private var nearbyData: [DosagePoint] {
    let length = visibleLength
    let start = position.addingTimeInterval(-4 * length)
    let end = position.addingTimeInterval(5 * length)
    return data.filter { $0.date >= start && $0.date < end }
  }

  // From the first period with a dose to the end of the current one, so scrolling reaches today
  private var domain: ClosedRange<Date> {
    let calendar = Calendar.current
    let end = calendar.dateInterval(of: resolution.component, for: max(data.map(\.date).max() ?? .now, .now))?.end ?? .now
    let start = min(firstPeriod ?? end, end.addingTimeInterval(-visibleLength))
    return start ... end
  }

  private static func visiblePeriods(for resolution: DosageStatScreen.DosageResolution) -> Int {
    switch resolution {
    case .day: 30
    case .week: 26
    case .month: 12
    case .year: 5
    }
  }

  private static func visibleLength(for resolution: DosageStatScreen.DosageResolution) -> TimeInterval {
    let day: TimeInterval = 24 * 60 * 60
    switch resolution {
    case .day: return 30 * day
    case .week: return 26 * 7 * day
    case .month: return 12 * 30.5 * day
    case .year: return 5 * 365.25 * day
    }
  }

  private var periodName: String {
    switch resolution {
    case .day: "day"
    case .week: "week"
    case .month: "month"
    case .year: "year"
    }
  }

  private var rangeFormat: Date.IntervalFormatStyle {
    switch resolution {
    case .day, .week: .interval.day().month(.abbreviated).year()
    case .month: .interval.month(.abbreviated).year()
    case .year: .interval.year()
    }
  }

  private func valueText(_ value: Double) -> String {
    value.formatted(.number.precision(.significantDigits(1 ... 3)))
  }
}

// Holds the scroll position outside of SwiftUI's state and reports it once scrolling pauses
private final class ScrollPositionBox {
  var value: Date
  var onSettle: ((Date) -> Void)?
  private var settleTask: Task<Void, Never>?

  init(_ value: Date) {
    self.value = value
  }

  func update(_ newValue: Date) {
    value = newValue
    settleTask?.cancel()
    settleTask = Task { @MainActor [weak self] in
      try? await Task.sleep(nanoseconds: 150_000_000)
      guard !Task.isCancelled, let self else { return }
      onSettle?(value)
    }
  }
}

// The bars alone, redrawn only when their data changes and not while scrolling
private struct DosageBars: View, Equatable {
  let data: [DosagePoint]
  let resolution: DosageStatScreen.DosageResolution
  let color: Color
  // Shown as a line when set
  let average: Double?
  // The y axis fits the bars on screen
  let largestVisible: Double
  let domain: ClosedRange<Date>
  let visibleLength: TimeInterval
  let selection: Date?
  // Called with the tapped date, or nil when the tap missed the domain
  let select: (Date?) -> Void
  @Binding var scrollPosition: Date

  static func == (lhs: DosageBars, rhs: DosageBars) -> Bool {
    lhs.resolution == rhs.resolution && lhs.color == rhs.color && lhs.average == rhs.average
      && lhs.largestVisible == rhs.largestVisible && lhs.domain == rhs.domain && lhs.selection == rhs.selection
      && lhs.data == rhs.data
  }

  var body: some View {
    tapSelectable(chart)
  }

  private var chart: some View {
    Chart {
      // The selected period's column, behind its bar
      if let selection, let period = Calendar.current.dateInterval(of: resolution.component, for: selection) {
        RectangleMark(xStart: .value("Start", period.start), xEnd: .value("End", period.end))
          .foregroundStyle(Color.primary.opacity(0.15))
          .cornerRadius(5)
      }
      ForEach(data, id: \.date) { point in
        BarMark(
          x: .value("Time", point.date, unit: resolution.component),
          y: .value("Dosage", point.dosage)
        )
        .foregroundStyle(color.opacity(average == nil ? 1 : 0.75))
      }
      // Scrolling only reaches as far as there are marks, so the ends of the domain get invisible ones
      ForEach([domain.lowerBound, domain.upperBound], id: \.self) { end in
        PointMark(x: .value("Time", end), y: .value("Dosage", 0))
          .opacity(0)
      }
      if let average {
        RuleMark(y: .value("Average", average))
          .foregroundStyle(Color.primary)
          .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
      }
    }
    .chartXAxis {
      axisMarks
    }
    .chartXScale(domain: domain)
    .chartYScale(domain: 0 ... max(largestVisible, average ?? 0, 1) * 1.1)
    .scrollableTimeAxis(length: visibleLength, position: $scrollPosition)
  }

  // A tap selects; drags stay with scrolling
  @ViewBuilder
  private func tapSelectable(_ chart: some View) -> some View {
    if #available(iOS 17.0, *) {
      chart.chartGesture { proxy in
        SpatialTapGesture().onEnded { value in
          select(proxy.value(atX: value.location.x, as: Date.self))
        }
      }
    } else {
      chart.chartOverlay { proxy in
        GeometryReader { geometry in
          Rectangle().fill(.clear).contentShape(Rectangle())
            .gesture(
              SpatialTapGesture().onEnded { value in
                let x = value.location.x - geometry[proxy.plotAreaFrame].origin.x
                select(proxy.value(atX: x, as: Date.self))
              }
            )
        }
      }
    }
  }

  @AxisContentBuilder
  private var axisMarks: some AxisContent {
    switch resolution {
    case .day:
      AxisMarks(values: .stride(by: .day, count: 2)) { _ in
        AxisValueLabel(format: .dateTime.day())
        AxisGridLine()
        AxisTick()
      }
    case .week:
      AxisMarks(values: .stride(by: .month, count: 1)) { _ in
        AxisValueLabel(format: .dateTime.month())
        AxisGridLine()
        AxisTick()
      }
    case .month:
      AxisMarks(values: .stride(by: .month, count: 1)) { _ in
        AxisValueLabel(format: .dateTime.month())
      }
    case .year:
      AxisMarks(values: .stride(by: .year, count: 1)) { _ in
        AxisValueLabel(format: .dateTime.year())
      }
    }
  }
}
