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

struct ExperienceOverview: View {
    let journal: StatsJournal

    var body: some View {
        let interval = TimeRange.last12Months.interval(earliest: journal.earliestDate)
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
        }
    }
}

#Preview {
    ExperienceOverview(journal: .mock)
        .padding()
}
