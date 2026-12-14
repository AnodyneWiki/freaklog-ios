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
        // A bar per substance of the year turned into hairlines, so only the top ones
        let topSubstances = Array(journal.totals(.experiences, in: interval).prefix(5))
        VStack(alignment: .leading) {
            Text("Total Experiences Last 12 Months")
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
            Text("Most Experiences Last 12 Months")
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.top, 12)
            Text(topSubstances.first?.name ?? "None")
                .font(.title2.bold())
            SubstanceOverviewChart(totals: topSubstances, colorMapping: journal.color(for:))
                .frame(height: CGFloat(topSubstances.count * 20))
        }
    }
}

#Preview {
    ExperienceOverview(journal: .mock)
        .padding()
}
