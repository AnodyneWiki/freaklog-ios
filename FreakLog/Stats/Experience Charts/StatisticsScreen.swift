import Charts
import SwiftUI

// Experiences, ingestions or doses over a time range: a stacked chart, then the substances ranked
struct StatisticsScreen: View {
  @FetchRequest(fetchRequest: PersistenceController.personalIngestionsRequest())
  private var ingestions: FetchedResults<Ingestion>

  @FetchRequest(fetchRequest: PersistenceController.experiencesRequest(prefetchingIngestions: true))
  private var experiences: FetchedResults<Experience>

  @FetchRequest(fetchRequest: PersistenceController.substanceCompanionsRequest())
  private var companions: FetchedResults<SubstanceCompanion>

  @State private var journal: StatsJournal?

  var body: some View {
    Group {
      if let journal {
        StatisticsScreenContent(journal: journal)
      } else {
        ProgressView().task { updateJournal() }
      }
    }
    .onChange(of: ingestions.count) { _ in updateJournal() }
    .onChange(of: experiences.count) { _ in updateJournal() }
  }

  private func updateJournal() {
    journal = StatsJournal(experiences: experiences, ingestions: ingestions, companions: companions)
  }
}

struct StatisticsScreenContent: View {
  let journal: StatsJournal

  @State private var mode = StatsMode.experiences
  @State private var timeRange = TimeRange.last12Months
  @State private var chosenUnit: String?
  @State private var isShowingAverage = false
  @State private var highlightedNames: Set<String> = []
  @State private var isShowingExplanation = false
  // The start of the period selected in the chart, which the list then shows alone
  @State private var selection: Date?

  var body: some View {
    let interval = timeRange.interval(earliest: journal.earliestDate)
    let period = timeRange.period(for: interval)
    let units = mode == .dosage ? journal.dosageUnits(in: interval) : []
    let chartUnit = chosenUnit.flatMap { units.contains($0) ? $0 : nil } ?? units.first
    let selected = selectedInterval(in: interval, period: period)
    let listInterval = selected ?? interval
    let totals = journal.totals(mode, in: listInterval)
    // The controls, chart and header stay in place; only the substances scroll
    VStack(spacing: 0) {
      VStack(spacing: 12) {
        Picker("Statistic", selection: $mode.animation(.easeInOut)) {
          ForEach(StatsMode.allCases) { mode in
            Text(mode.title).tag(mode)
          }
        }
        .pickerStyle(.segmented)
        TimeRangePicker(value: $timeRange, interval: interval)
        if units.count > 1 {
          HStack {
            Text("Chart Unit")
              .foregroundStyle(.secondary)
            Spacer()
            Picker("Chart Unit", selection: Binding { chartUnit ?? "" } set: { chosenUnit = $0 }) {
              ForEach(units, id: \.self) { unit in
                Text(unitTitle(unit)).tag(unit)
              }
            }
            .pickerStyle(.menu)
            .labelsHidden()
          }
        }
        StatsChart(
          bars: journal.bars(mode, in: interval, per: period, unit: chartUnit),
          interval: interval,
          period: period,
          valueText: { chartValueText($0, unit: chartUnit) },
          colorMapping: color(for:),
          selection: $selection,
          isShowingAverage: isShowingAverage
        )
        .padding(.top, 4)
      }
      .padding(.horizontal)
      .padding(.top, 4)
      listHeader(interval: interval, selected: selected, period: period)
        .padding(.horizontal)
        .padding(.top, 16)
        .padding(.bottom, 8)
      List {
        if totals.isEmpty {
          Text(emptyText)
            .foregroundStyle(.secondary)
            .listRowSeparator(.hidden)
        }
        ForEach(totals) { total in
          let row = StatsSubstanceRow(
            name: total.name,
            valueText: totalText(total),
            color: color(for: total.name),
            ratio: ratio(of: total, in: totals)
          )
          NavigationLink(value: GlobalNavigationDestination.dosageStat(substanceName: total.substanceName)) {
            row
          }
          .listRowBackground(row.background)
          .listRowInsets(EdgeInsets(top: 2, leading: 16, bottom: 2, trailing: 16))
          .listRowSeparator(.hidden)
          .contextMenu {
            highlightButton(for: total.name)
          }
        }
        let withoutDose = journal.ingestionsWithoutDose(in: listInterval)
        if mode == .dosage, withoutDose > 0 {
          Text("\(withoutDose.with(pluralizableUnit: ingestionUnit)) without a dose aren't counted.")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .listRowSeparator(.hidden)
        }
      }
      .listStyle(.plain)
      .scrollContentMarginsTop()
    }
    .navigationTitle("Statistics")
    .navigationBarTitleDisplayMode(.inline)
    .onChange(of: mode) { _ in selection = nil }
    .onChange(of: timeRange) { _ in selection = nil }
    .toolbar {
      ToolbarItem(placement: .primaryAction) {
        Menu {
          Toggle(isOn: $isShowingAverage.animation()) {
            Label("Show Average", systemImage: "chart.bar.xaxis")
          }
          if !highlightedNames.isEmpty {
            Button {
              withAnimation { highlightedNames = [] }
            } label: {
              Label("Clear Highlights", systemImage: "circle.slash")
            }
          }
        } label: {
          Label("Options", systemImage: "ellipsis")
        }
      }
    }
    .alert(mode.title, isPresented: $isShowingExplanation) {
      Button("OK", role: .cancel) {}
    } message: {
      Text(mode.explanation + " Tap a bar to list its period alone, and long press a substance to highlight it in the chart.")
    }
  }

  // With a period selected, the header names it and zooms into it
  @ViewBuilder
  private func listHeader(interval: DateInterval, selected: DateInterval?, period: Calendar.Component) -> some View {
    HStack {
      if let selected {
        Button {
          zoom(into: selected)
        } label: {
          HStack {
            Text(header(span: periodDescription(selected, period: period), count: journal.count(mode, in: selected)))
              .multilineTextAlignment(.leading)
            Spacer(minLength: 8)
            if period != .day {
              Image(systemName: "chevron.right")
            }
          }
          .font(.headline)
          .foregroundStyle(Color.accentColor)
        }
        .disabled(period == .day)
      } else {
        Text(header(span: timeRange.description(of: interval), count: journal.count(mode, in: interval)))
          .font(.headline)
          .foregroundStyle(.secondary)
        Spacer(minLength: 8)
        Button {
          isShowingExplanation = true
        } label: {
          Label("How It Counts", systemImage: "info.circle")
            .labelStyle(.iconOnly)
            .font(.title3)
        }
      }
    }
    .frame(minHeight: 28)
  }

  // The selected period, cut to the range shown
  private func selectedInterval(in interval: DateInterval, period: Calendar.Component) -> DateInterval? {
    guard let selection, let selected = Calendar.current.dateInterval(of: period, for: selection) else { return nil }
    return selected.intersection(with: interval)
  }

  // Shows the period as chosen dates, with smaller bars
  private func zoom(into selected: DateInterval) {
    withAnimation {
      timeRange = .custom(selected)
    }
  }

  private func periodDescription(_ selected: DateInterval, period: Calendar.Component) -> String {
    let start = selected.start
    switch period {
    case .day: return "on \(start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).year()))"
    case .weekOfYear: return "in the week of \(start.formatted(.dateTime.day().month(.abbreviated).year()))"
    case .month: return "in \(start.formatted(.dateTime.month(.wide).year()))"
    default: return "in \(start.formatted(.dateTime.year()))"
    }
  }

  private let experienceUnit = PluralizableUnit(singular: "experience", plural: "experiences")
  private let ingestionUnit = PluralizableUnit(singular: "ingestion", plural: "ingestions")

  private func header(span: String, count: Int) -> String {
    switch mode {
    case .experiences: return "\(count.with(pluralizableUnit: experienceUnit).capitalizedFirst) \(span)"
    case .ingestions: return "\(count.with(pluralizableUnit: ingestionUnit).capitalizedFirst) \(span)"
    case .dosage: return "Doses \(span)"
    }
  }

  private var emptyText: String {
    switch mode {
    case .experiences: "No experiences in this time"
    case .ingestions: "No ingestions in this time"
    case .dosage: "No doses in this time"
    }
  }

  private func totalText(_ total: StatsJournal.Total) -> String {
    switch mode {
    case .experiences: Int(total.value).with(pluralizableUnit: experienceUnit)
    case .ingestions: Int(total.value).with(pluralizableUnit: ingestionUnit)
    case .dosage: doseText(total.value, unit: total.unit)
    }
  }

  private func chartValueText(_ value: Double, unit: String?) -> String {
    switch mode {
    case .experiences: value.with(pluralizableUnit: experienceUnit)
    case .ingestions: value.with(pluralizableUnit: ingestionUnit)
    case .dosage: doseText(value, unit: unit)
    }
  }

  private func doseText(_ value: Double, unit: String?) -> String {
    let number = value.formatted(.number.precision(.fractionLength(0 ... 2)))
    guard let unit, !unit.isEmpty else { return number }
    return "\(number) \(unit)"
  }

  private func unitTitle(_ unit: String) -> String {
    unit.isEmpty ? "No Unit" : unit
  }

  // Doses only compare within their unit
  private func ratio(of total: StatsJournal.Total, in totals: [StatsJournal.Total]) -> Double {
    let largest = totals.filter { $0.unit == total.unit }.map(\.value).max() ?? 0
    return largest > 0 ? total.value / largest : 0
  }

  private func color(for name: String) -> Color {
    if highlightedNames.isEmpty || highlightedNames.contains(name) {
      journal.color(for: name)
    } else {
      Color.gray.opacity(0.3)
    }
  }

  private func highlightButton(for name: String) -> some View {
    Button {
      withAnimation {
        if highlightedNames.contains(name) {
          highlightedNames.remove(name)
        } else {
          highlightedNames.insert(name)
        }
      }
    } label: {
      if highlightedNames.contains(name) {
        Label("Remove Highlight", systemImage: "circle.slash")
      } else {
        Label("Highlight in Chart", systemImage: "highlighter")
      }
    }
  }
}

extension View {
  // The controls sit right below the navigation bar, like a toolbar
  @ViewBuilder
  fileprivate func scrollContentMarginsTop() -> some View {
    if #available(iOS 17.0, *) {
      contentMargins(.top, 0, for: .scrollContent)
    } else {
      self
    }
  }
}

extension String {
  fileprivate var capitalizedFirst: String {
    prefix(1).uppercased() + dropFirst()
  }
}

#Preview {
  NavigationStack {
    StatisticsScreenContent(journal: .mock)
  }
}
