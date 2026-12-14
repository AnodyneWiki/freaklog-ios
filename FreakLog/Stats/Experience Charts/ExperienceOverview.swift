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

// The card of the statistics: experiences per month of the last 12 months and the substances in most of them
struct ExperienceOverview: View {
    let journal: StatsJournal

    var body: some View {
        let interval = TimeRange.last12Months.interval(earliest: journal.earliestDate)
        let topSubstances = journal.totals(.experiences, in: interval).prefix(3)
        VStack(alignment: .leading) {
            Text("Experiences Last 12 Months")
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
            if !topSubstances.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(topSubstances) { total in
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(journal.color(for: total.name))
                                .frame(width: 4, height: 16)
                            Text(total.name)
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Spacer()
                            Text(Int(total.value).with(pluralizableUnit: PluralizableUnit(singular: "experience", plural: "experiences")))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(.top, 8)
            }
        }
    }
}

#Preview {
    ExperienceOverview(journal: .mock)
        .padding()
}
