import Charts
import SwiftUI

struct ExperienceOverviewChart: View {
    let bars: [StatsJournal.Bar]
    let interval: DateInterval
    let colorMapping: (String) -> Color

    var body: some View {
        Chart(bars) {
            BarMark(
                x: .value("Month", $0.period, unit: .month),
                y: .value("Experiences", $0.value)
            )
            .foregroundStyle(by: .value("Substance", $0.name))
        }
        .chartXScale(domain: interval.start ... interval.end)
        .chartForegroundStyleScale(mapping: colorMapping)
        .chartLegend(.hidden)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
    }
}

struct SubstanceOverviewChart: View {
    let totals: [StatsJournal.Total]
    let colorMapping: (String) -> Color

    var body: some View {
        Chart(totals) { total in
            BarMark(
                x: .value("Experiences", total.value),
                y: .value("Substance", total.name)
            )
            .foregroundStyle(by: .value("Substance", total.name))
            .opacity(total.id == totals.first?.id ? 1 : 0.5)
        }
        .chartForegroundStyleScale(mapping: colorMapping)
        .chartLegend(.hidden)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
    }
}

// The card of the statistics: the two cards it replaced, experiences per month and the substances in most of them
struct ExperienceOverview: View {
    let journal: StatsJournal

    var body: some View {
        let interval = TimeRange.last12Months.interval(earliest: journal.earliestDate)
        let totals = journal.totals(.experiences, in: interval)
        // The two cards it replaced, split by a divider
        VStack(alignment: .leading) {
            // The span of both halves, once
            HStack(alignment: .firstTextBaseline) {
                Text("Total Experiences")
                Spacer()
                Text("Last 12 Months")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            Text("\(journal.count(.experiences, in: interval), format: .number) Experiences")
                .font(.title2.bold())
            ExperienceOverviewChart(
                bars: journal.bars(.experiences, in: interval, per: .month),
                interval: interval,
                colorMapping: journal.color(for:)
            )
            .frame(height: 100)
            Divider()
                .padding(.vertical, 8)
            Text("Most Experiences")
                .font(.callout)
                .foregroundStyle(.secondary)
            Text(totals.first?.name ?? "None")
                .font(.title2.bold())
            SubstanceOverviewChart(totals: totals, colorMapping: journal.color(for:))
                .frame(height: totals.count < 5 ? CGFloat(totals.count * 20) : 100)
        }
    }
}

#Preview {
    ExperienceOverview(journal: .mock)
        .padding()
}
