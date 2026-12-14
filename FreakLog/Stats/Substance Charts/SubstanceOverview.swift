import Charts
import SwiftUI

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

struct SubstanceOverview: View {
    let journal: StatsJournal

    var body: some View {
        let totals = journal.totals(.experiences, in: TimeRange.last12Months.interval(earliest: journal.earliestDate))
        VStack(alignment: .leading) {
            Text("Most Experiences Last 12 Months")
                .foregroundStyle(.secondary)
            Text(totals.first?.name ?? "None")
                .font(.title2.bold())
            SubstanceOverviewChart(totals: totals, colorMapping: journal.color(for:))
                .frame(height: totals.count < 5 ? CGFloat(totals.count * 20) : 100)
        }
    }
}

#Preview {
    SubstanceOverview(journal: .mock)
        .padding()
}
