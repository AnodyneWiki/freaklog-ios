import Charts
import SwiftUI

// Stacked bars per day, week, month or year over the whole range; tapping or dragging selects one period
struct StatsChart: View {
  let bars: [StatsJournal.Bar]
  let interval: DateInterval
  let period: Calendar.Component
  // Formats the average, e.g. "3 experiences" or "200 mg"
  let valueText: (Double) -> String
  let colorMapping: (String) -> Color
  // The start of the selected period
  @Binding var selection: Date?
  var isShowingAverage = false
  var height: CGFloat = 210

  @Environment(\.layoutDirection) private var layoutDirection

  var body: some View {
    Chart {
      ForEach(bars) { bar in
        BarMark(
          x: .value("Date", bar.period, unit: period),
          y: .value("Value", bar.value)
        )
        .foregroundStyle(by: .value("Substance", bar.name))
      }
      if isShowingAverage {
        RuleMark(y: .value("Average", average))
          .foregroundStyle(Color.primary)
          .lineStyle(StrokeStyle(lineWidth: 2, dash: [6, 4]))
          .annotation(position: .top, alignment: .leading) {
            Text("Average: \(valueText(average))")
              .font(.caption.bold())
              .padding(.horizontal, 4)
              .background(.background.opacity(0.8), in: RoundedRectangle(cornerRadius: 4))
          }
      }
    }
    .chartXScale(domain: domain.start ... domain.end)
    .chartXAxis {
      AxisMarks(values: .stride(by: period, count: labelStride)) { _ in
        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
        AxisTick()
        AxisValueLabel(format: axisLabelFormat, centered: true)
      }
    }
    .chartForegroundStyleScale(mapping: colorMapping)
    .chartLegend(.hidden)
    .chartOverlay { proxy in
      GeometryReader { geometry in
        Rectangle().fill(.clear).contentShape(Rectangle())
          .gesture(
            SpatialTapGesture()
              .onEnded { value in
                let period = period(at: value.location, proxy: proxy, geometry: geometry)
                withAnimation(.easeInOut(duration: 0.2)) {
                  selection = selection == period ? nil : period
                }
              }
              .exclusively(
                before: DragGesture(minimumDistance: minimumDistanceForDetectingDragGesture)
                  .onChanged { value in
                    if let period = period(at: value.location, proxy: proxy, geometry: geometry), period != selection {
                      selection = period
                    }
                  }
              )
          )
        // The outline of the selected period's column, over its bar
        selectionColumn(proxy: proxy, geometry: geometry) { shape in
          shape.strokeBorder(Color.secondary, lineWidth: 1.5)
        }
        .allowsHitTesting(false)
      }
    }
    // The selected period's column, behind its bar
    .chartBackground { proxy in
      GeometryReader { geometry in
        selectionColumn(proxy: proxy, geometry: geometry) { shape in
          shape.fill(Color(.secondarySystemFill))
        }
      }
    }
    .frame(height: height)
  }

  @ViewBuilder
  private func selectionColumn(
    proxy: ChartProxy,
    geometry: GeometryProxy,
    @ViewBuilder style: (RoundedRectangle) -> some View
  ) -> some View {
    if let selection, let selected = Calendar.current.dateInterval(of: period, for: selection),
       let startX = proxy.position(forX: selected.start), let endX = proxy.position(forX: selected.end),
       let plotFrame = proxy.plotFrame {
      let plotArea = geometry[plotFrame]
      let minX = min(startX, endX) + plotArea.minX
      let width = abs(endX - startX)
      let x = layoutDirection == .rightToLeft ? geometry.size.width - minX - width : minX
      let inset = min(4, width * 0.08)
      style(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .frame(width: max(0, width - 2 * inset), height: plotArea.height)
        .offset(x: x + inset, y: plotArea.minY)
    }
  }

  private func period(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) -> Date? {
    guard let plotFrame = proxy.plotFrame else { return nil }
    let x = location.x - geometry[plotFrame].origin.x
    guard let date = proxy.value(atX: x) as Date?, interval.containsHalfOpen(date) else { return nil }
    return Calendar.current.dateInterval(of: period, for: date)?.start
  }

  // Whole periods, so the first and last bars of chosen dates fit
  private var domain: DateInterval {
    let calendar = Calendar.current
    let start = calendar.dateInterval(of: period, for: interval.start)?.start ?? interval.start
    let lastMoment = interval.end.addingTimeInterval(-1)
    let end = calendar.dateInterval(of: period, for: max(lastMoment, interval.start))?.end ?? interval.end
    return DateInterval(start: start, end: end)
  }

  private var periodCount: Int {
    let components = Calendar.current.dateComponents([period], from: domain.start, to: domain.end)
    return max(1, components.value(for: period) ?? 1)
  }

  // Every period counted, also the empty ones
  private var average: Double {
    bars.map(\.value).reduce(0, +) / Double(periodCount)
  }

  // About seven labels at most, every month of a year
  private var labelStride: Int {
    if period == .month, periodCount <= 12 { return 1 }
    return max(1, Int((Double(periodCount) / 7).rounded(.up)))
  }

  private var axisLabelFormat: Date.FormatStyle {
    switch period {
    case .day: .dateTime.day()
    case .weekOfYear: .dateTime.day().month(.abbreviated)
    case .month: periodCount <= 12 ? .dateTime.month(.narrow) : .dateTime.month(.abbreviated)
    default: .dateTime.year()
    }
  }
}

#Preview {
  let journal = StatsJournal.mock
  let interval = TimeRange.last12Months.interval(earliest: journal.earliestDate)
  List {
    StatsChart(
      bars: journal.bars(.experiences, in: interval, per: .month),
      interval: interval,
      period: .month,
      valueText: { $0.with(pluralizableUnit: PluralizableUnit(singular: "experience", plural: "experiences")) },
      colorMapping: journal.color(for:),
      selection: .constant(nil)
    )
  }
}
