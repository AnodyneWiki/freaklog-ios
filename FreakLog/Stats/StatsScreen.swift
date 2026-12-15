import Charts
import CoreData
import SwiftUI

struct StatsScreen: View {
    @FetchRequest(fetchRequest: PersistenceController.personalIngestionsRequest())
    var ingestions: FetchedResults<Ingestion>

    @FetchRequest(fetchRequest: PersistenceController.experiencesRequest(prefetchingIngestions: true))
    var experiences: FetchedResults<Experience>

    @FetchRequest(fetchRequest: PersistenceController.substanceCompanionsRequest())
    var substanceCompanions: FetchedResults<SubstanceCompanion>

    // Locations rather than ingestions, so that editing a location updates the map
    @FetchRequest(fetchRequest: PersistenceController.personalIngestionLocationsRequest())
    var ingestionLocations: FetchedResults<ExperienceLocation>

    @State private var journal: StatsJournal?
    @State private var toleranceWindows: [ToleranceWindow] = []
    @State private var substancesInIngestionsButNotToleranceChart: [String] = []

    @AppStorage(PersistenceController.isEyeOpenKey2) var isEyeOpen: Bool = false

    var body: some View {
        Group {
            if let journal {
                StatsScreenContent(
                    journal: journal,
                    toleranceWindows: toleranceWindows,
                    substancesInIngestionsButNotChart: substancesInIngestionsButNotToleranceChart,
                    mapPlaces: IngestionMapPlace.places(from: ingestionLocations.compactMap(\.ingestion)),
                    isEyeOpen: isEyeOpen
                )
            } else {
                ProgressView().task {
                    calculateStats()
                }
            }
        }.onChange(of: ingestions.count) {
            calculateStats()
        }
    }

    private func calculateStats() {
        journal = StatsJournal(experiences: experiences, ingestions: ingestions, companions: substanceCompanions)
        let ingestionsLast90Days = ingestions.prefix { ing in
            Calendar.current.numberOfDaysBetween(ing.timeUnwrapped, and: Date()) <= 90
        }
        let substanceDays = ingestionsLast90Days.map { ing in
            SubstanceAndDay(substanceName: ing.substanceNameUnwrapped, day: ing.timeUnwrapped)
        }
        let chartData = ExperienceLogic.chartData(for: Array(substanceDays), substanceCompanions: Array(substanceCompanions))
        toleranceWindows = chartData.toleranceWindows
        substancesInIngestionsButNotToleranceChart = chartData.namesOfSubstancesWithMissingTolerance
    }
}

extension Calendar {
    // swiftlint:disable identifier_name
    func numberOfDaysBetween(_ from: Date, and to: Date) -> Int {
        let fromDate = startOfDay(for: from)
        let toDate = startOfDay(for: to)
        let numberOfDays = dateComponents([.day], from: fromDate, to: toDate)
        return numberOfDays.day!
    }
    // swiftlint:enable identifier_name
}

struct StatsScreenContent: View {
    let journal: StatsJournal
    let toleranceWindows: [ToleranceWindow]
    let substancesInIngestionsButNotChart: [String]
    let mapPlaces: [IngestionMapPlace]
    let isEyeOpen: Bool

    var body: some View {
        List {
            Section {
                NavigationLink(value: GlobalNavigationDestination.statistics) {
                    ExperienceOverview(journal: journal)
                }
            }
            if !mapPlaces.isEmpty {
                Section {
                    // The map fills the card, so it opens without a disclosure indicator
                    Button {
                        Navigator.shared.openInCurrentTab(.ingestionMap(scope: .journal))
                    } label: {
                        IngestionMapPreview(places: mapPlaces, style: .heatmap)
                            .frame(height: 200)
                    }
                    .listRowInsets(EdgeInsets())
                    .accessibilityLabel("Map")
                } footer: {
                    let count = IngestionMapPlace.count(of: mapPlaces)
                    Text(count == 1 ? "1 place" : "\(count, format: .number) places")
                }
            }
            if isEyeOpen {
                Section {
                    NavigationLink(value: GlobalNavigationDestination.toleranceChart) {
                        ToleranceChartOverView(toleranceWindows: toleranceWindows)
                    }
                } footer: {
                    // The tolerance chart names them
                    if !substancesInIngestionsButNotChart.isEmpty {
                        let count = substancesInIngestionsButNotChart.count
                        Text(count == 1 ? "1 substance without tolerance info isn't shown" : "\(count) substances without tolerance info aren't shown")
                    }
                }
            }
        }.navigationTitle("Your Stats")
    }
}

#Preview {
    NavigationStack {
        StatsScreenContent(
            journal: .mock,
            toleranceWindows: ToleranceChartPreviewDataProvider.mock1,
            substancesInIngestionsButNotChart: ["2C-B", "DMT"],
            mapPlaces: [],
            isEyeOpen: true
        )
    }
}
