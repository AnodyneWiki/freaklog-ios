import Charts
import HealthKit
import SwiftUI

enum HeartRatePhase {
    case idle
    case loading
    case loaded([HeartRateReading])
    case failed

    var readings: [HeartRateReading] {
        if case .loaded(let readings) = self { return readings }
        return []
    }
}

struct HeartRateOverlayRow: View {
    @Binding var isEnabled: Bool
    let phase: HeartRatePhase
    let onRetry: () -> Void

    var body: some View {
        Toggle(isOn: $isEnabled) {
            HStack(spacing: 8) {
                Label("Heart Rate", systemImage: isEnabled ? "heart.fill" : "heart")
                    .foregroundStyle(isEnabled ? Color.pink : Color.primary)
                if isEnabled {
                    switch phase {
                    case .loading:
                        ProgressView()
                            .controlSize(.small)
                    case .loaded(let readings) where readings.isEmpty:
                        Text("No samples")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    case .failed:
                        Button("Retry", action: onRetry)
                            .font(.caption)
                            .buttonStyle(.borderless)
                    default:
                        EmptyView()
                    }
                }
            }
        }
        .tint(.pink)
    }
}

struct HeartRateOverlayLoader: ViewModifier {
    let timelineModel: TimelineModel?
    let isEnabled: Bool
    @Binding var phase: HeartRatePhase
    let reloadCount: Int

    @Environment(\.scenePhase) private var scenePhase

    private var window: DateInterval? {
        guard let timelineModel, timelineModel.isWorthDrawing, ExperienceHeartRateScreen.isAvailable else { return nil }
        return ExperienceHeartRateScreen.window(for: timelineModel)
    }

    private var taskKey: String {
        "\(isEnabled)|\(scenePhase == .active)|\(timelineModel?.startTime.timeIntervalSince1970 ?? 0)|\(timelineModel?.totalWidth ?? 0)|\(reloadCount)"
    }

    func body(content: Content) -> some View {
        content
            .task(id: taskKey) {
                guard isEnabled, scenePhase == .active, let window else {
                    phase = .idle
                    return
                }
                await readHeartRate(in: window, phase: $phase)
            }
            .onChange(of: scenePhase) { _, newPhase in
                if newPhase == .background {
                    phase = .idle
                }
            }
    }
}

extension View {
    func loadHeartRateOverlay(
        for timelineModel: TimelineModel?,
        isEnabled: Bool,
        phase: Binding<HeartRatePhase>,
        reloadCount: Int = 0
    ) -> some View {
        modifier(HeartRateOverlayLoader(
            timelineModel: timelineModel,
            isEnabled: isEnabled,
            phase: phase,
            reloadCount: reloadCount
        ))
    }
}

@MainActor
func readHeartRate(in window: DateInterval, phase: Binding<HeartRatePhase>) async {
    phase.wrappedValue = .loading
    let healthStore = HKHealthStore()
    let type = HKQuantityType(.heartRate)
    do {
        try await healthStore.requestAuthorization(toShare: [], read: [type])
        try Task.checkCancellation()
        let predicate = HKQuery.predicateForSamples(withStart: window.start, end: window.end, options: [])
        let query = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)],
            limit: nil
        )
        let samples = try await query.result(for: healthStore)
        try Task.checkCancellation()
        let unit = HKUnit.count().unitDivided(by: .minute())
        let readings = samples.compactMap { sample -> HeartRateReading? in
            let beatsPerMinute = sample.quantity.doubleValue(for: unit)
            guard beatsPerMinute.isFinite, beatsPerMinute > 0 else { return nil }
            return HeartRateReading(
                id: sample.uuid, time: sample.startDate,
                beatsPerMinute: beatsPerMinute, source: sample.sourceRevision.source.name
            )
        }
        phase.wrappedValue = .loaded(readings)
    } catch is CancellationError {
        phase.wrappedValue = .idle
    } catch {
        phase.wrappedValue = .failed
    }
}

struct ExperienceHeartRateScreen: View {
    let window: DateInterval
    @State private var phase = HeartRatePhase.idle
    @State private var request: UUID?

    static var isAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    static func window(for timelineModel: TimelineModel, now: Date = .now) -> DateInterval? {
        let start = timelineModel.startTime
        guard start < now else { return nil }
        let end = min(max(timelineModel.timeRange.upperBound, start.addingTimeInterval(3_600)), now)
        guard start < end else { return nil }
        return DateInterval(start: start, end: end)
    }

    static func window(for experience: Experience, includesRatings: Bool = false, now: Date = .now) -> DateInterval? {
        let ingestionDates = experience.myIngestionsSorted.flatMap { [$0.time, $0.endTime].compactMap { $0 } }
        let noteDates = experience.timedNotesSorted.filter(\.isPartOfTimeline).compactMap(\.time)
        let ratingDates = includesRatings ? experience.ratingsWithTimeSorted.compactMap(\.time) : []
        let dates = ingestionDates + noteDates + ratingDates
        guard let start = dates.min(), let latest = dates.max(), start < now else { return nil }
        let end = start == latest ? start.addingTimeInterval(3_600) : latest
        return DateInterval(start: start, end: min(end, now))
    }

    var body: some View {
        List {
            Section("Experience Window") {
                LabeledContent("From", value: window.start.formatted(date: .abbreviated, time: .shortened))
                LabeledContent("Through", value: window.end.formatted(date: .abbreviated, time: .shortened))
            }
            Section {
                if Self.isAvailable {
                    content
                } else {
                    Text("Apple Health is unavailable on this device.")
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("Measured Heart Rate")
            } footer: {
                Text("Readings stay in this view and are excluded from journal exports and backups.")
            }
        }
        .navigationTitle("Heart Rate")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: request) {
            guard request != nil else { return }
            await readHeartRate(in: window, phase: $phase)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .idle:
            Button("Read from Apple Health") { request = UUID() }
        case .loading:
            ProgressView("Reading from Apple Health…")
        case .failed:
            Text("Heart rate couldn’t be loaded.").foregroundStyle(.secondary)
            Button("Try Again") { request = UUID() }
        case .loaded(let readings):
            if readings.isEmpty {
                Text("No samples available").foregroundStyle(.secondary)
                Text("Check this date range and FreakLog’s access in Apple Health.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                Chart(readings) { reading in
                    PointMark(
                        x: .value("Time", reading.time),
                        y: .value("Heart Rate", reading.beatsPerMinute)
                    )
                    .foregroundStyle(Color.pink)
                }
                .chartXScale(domain: window.start...window.end)
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxisLabel("bpm")
                .frame(height: 180)
                .privacySensitive()
                NavigationLink {
                    readingsList(readings)
                } label: {
                    LabeledContent("Readings", value: readings.count.formatted())
                }
            }
            Button("Refresh Readings") { request = UUID() }
        }
    }

    private func readingsList(_ readings: [HeartRateReading]) -> some View {
        List(readings) { reading in
            LabeledContent {
                Text("\(reading.beatsPerMinute, format: .number.precision(.fractionLength(0...1))) bpm")
            } label: {
                Text(reading.time, format: .dateTime.month().day().hour().minute().second())
                Text(reading.source)
            }
            .privacySensitive()
        }
        .navigationTitle("Readings")
        .navigationBarTitleDisplayMode(.inline)
    }
}
