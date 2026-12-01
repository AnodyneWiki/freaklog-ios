import SwiftUI

struct DynamicExperienceScreen: View {
    let ingestions: [Ingestion]

    @AppStorage(PersistenceController.timeDisplayStyleKey) private var saveableTimeDisplayStyle: SaveableTimeDisplayStyle = .auto
    @AppStorage(PersistenceController.isEyeOpenKey2) var isEyeOpen: Bool = false
    @AppStorage(PersistenceController.isHidingDosageDotsKey) var isHidingDosageDots: Bool = false
    @AppStorage(PersistenceController.isHidingToleranceChartInExperienceKey) var isHidingToleranceChartInExperience: Bool = false
    @AppStorage(PersistenceController.isHidingSubstanceInfoInExperienceKey) var isHidingSubstanceInfoInExperience: Bool = false
    @AppStorage(PersistenceController.areRedosesDrawnIndividuallyKey) var areRedosesDrawnIndividually: Bool = true
    @AppStorage(PersistenceController.independentSubstanceHeightKey) var areSubstanceHeightsIndependent: Bool = true
    @AppStorage(PersistenceController.dynamicExperienceRangeHoursKey) var dynamicRange: DynamicRangeOption = .twentyFourHours
    @AppStorage(PersistenceController.isShowingHeartRateOnTimelineKey) private var isShowingHeartRate = false
    @State private var heartRatePhase: HeartRatePhase = .idle
    @State private var heartRateReloadCount = 0

    var timeDisplayStyle: TimeDisplayStyle {
        saveableTimeDisplayStyle.resolved(isCurrent: ingestions.contains { dynamicRange.containsRecent($0.timeUnwrapped) })
    }

    var body: some View {
        let myIngestions = ExperienceLogic.myIngestions(from: ingestions)
        let timelineModel = ExperienceLogic.dynamicTimelineModel(
            from: myIngestions,
            range: dynamicRange,
            areRedosesDrawnIndividually: areRedosesDrawnIndividually,
            areSubstanceHeightsIndependent: areSubstanceHeightsIndependent
        )

        List {
            if timelineModel.isWorthDrawing {
                let readings = isShowingHeartRate ? heartRatePhase.readings : []
                Section {
                    EffectTimeline(
                        timelineModel: timelineModel,
                        height: 200,
                        timeDisplayStyle: timeDisplayStyle,
                        heartRateReadings: readings
                    )
                    if ExperienceHeartRateScreen.isAvailable,
                       ExperienceHeartRateScreen.window(for: timelineModel) != nil {
                        HeartRateOverlayRow(
                            isEnabled: $isShowingHeartRate,
                            phase: heartRatePhase,
                            onRetry: { heartRateReloadCount += 1 }
                        )
                    }
                } header: {
                    HStack {
                        Text("Timeline")
                        Spacer()
                        NavigationLink {
                            TimelineScreen(
                                timelineModel: timelineModel,
                                timeDisplayStyle: timeDisplayStyle,
                                heartRateReadings: readings
                            )
                        } label: {
                            Label("Timeline screen", systemImage: "arrow.down.left.and.arrow.up.right.square").labelStyle(.iconOnly)
                        }
                    }
                }
                
                if isEyeOpen {
                    let cumulativeDoses = ExperienceLogic.myCumulativeDoses(from: myIngestions, includeSingleIngestions: true)
                    if !cumulativeDoses.isEmpty {
                        CumulativeDoseSection(
                            title: "Cumulative Dose over past \(dynamicRange.text)",
                            cumulativeDoses: cumulativeDoses.sorted { $0.firstIngestionTime < $1.firstIngestionTime },
                            isHidingDosageDots: isHidingDosageDots,
                            isEyeOpen: isEyeOpen
                        )
                    }
                }
            }

            if isEyeOpen && !isHidingToleranceChartInExperience {
                let chartData = ExperienceLogic.chartData(for: ingestions)
                if !chartData.toleranceWindows.isEmpty {
                    ToleranceChartSection(
                        chartData: chartData,
                        experienceStartDate: ingestions.first?.timeUnwrapped ?? Date(),
                        isTimeRelative: timeDisplayStyle == .relativeToNow
                    )
                }
            }

            if isEyeOpen && !isHidingSubstanceInfoInExperience {
                SubstanceInfoSections(
                    substancesUsed: ExperienceLogic.substancesUsed(from: ingestions),
                    interactions: ExperienceLogic.interactions(from: ingestions)
                )
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("Overview")
                    .font(.headline)
            }
        }
        .loadHeartRateOverlay(
            for: timelineModel,
            isEnabled: isShowingHeartRate,
            phase: $heartRatePhase,
            reloadCount: heartRateReloadCount
        )
    }
}
