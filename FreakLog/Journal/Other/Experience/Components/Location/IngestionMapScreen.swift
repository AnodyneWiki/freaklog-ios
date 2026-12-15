import MapKit
import SwiftUI

// Which ingestions a map shows: the user's own in the whole journal, or all of one experience
enum IngestionMapScope: Hashable {
    case journal
    case experience(Experience)
}

struct IngestionMapScreen: View {
    let scope: IngestionMapScope

    var body: some View {
        Group {
            switch scope {
            case .journal:
                JournalMapScreen()
            case let .experience(experience):
                ExperienceMapScreen(experience: experience)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct JournalMapScreen: View {
    @FetchRequest(fetchRequest: PersistenceController.personalIngestionLocationsRequest())
    private var locations: FetchedResults<ExperienceLocation>

    @State private var style = IngestionMapStyle.pins
    @State private var timeRange = TimeRange.years

    var body: some View {
        let ingestions = locations.compactMap(\.ingestion)
        let interval = timeRange.interval(earliest: ingestions.map(\.timeUnwrapped).min())
        let places = IngestionMapPlace.places(from: ingestions.filter { interval.contains($0.timeUnwrapped) })
        PlacesMap(places: places, style: style) {
            VStack(spacing: 8) {
                Picker("Map Style", selection: $style) {
                    ForEach(IngestionMapStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                TimeRangePicker(value: $timeRange, interval: interval)
            }
        } details: { place, open in
            let experiences = place.ingestions.compactMap(\.experience).uniqued()
                .sorted { $0.sortDateUnwrapped > $1.sortDateUnwrapped }
            Section(experiences.count == 1 ? "1 Experience" : "\(experiences.count) Experiences") {
                ForEach(experiences) { experience in
                    Button {
                        open(.experience(experience: experience))
                    } label: {
                        PlaceDetailRow(
                            color: SubstanceColor.blend(experience.ingestionsSorted.map(\.substanceColor))?.swiftUIColor ?? .secondary,
                            title: experience.titleUnwrapped,
                            subtitle: experience.distinctUsedSubstanceNames.formatted(.list(type: .and)),
                            // Unless the title already is the date
                            date: experience.titleUnwrapped == experience.sortDateUnwrapped.asDateString
                                ? nil : experience.sortDateUnwrapped.formatted(date: .abbreviated, time: .omitted),
                            opens: true
                        )
                    }
                    .tint(.primary)
                }
            }
        }
        .navigationTitle("Map")
    }
}

private struct ExperienceMapScreen: View {
    @ObservedObject var experience: Experience

    var body: some View {
        PlacesMap(places: IngestionMapPlace.places(from: experience.ingestionsSorted), style: .pins) {
            EmptyView()
        } details: { place, _ in
            Section(place.ingestions.count == 1 ? "1 Ingestion" : "\(place.ingestions.count) Ingestions") {
                ForEach(place.ingestions) { ingestion in
                    PlaceDetailRow(
                        color: ingestion.substanceColor.swiftUIColor,
                        title: PersistenceController.shared.displayName(for: ingestion.substanceNameUnwrapped),
                        subtitle: ingestion.isMine ? nil : ingestion.consumerNameUnwrapped,
                        date: ingestion.timeUnwrapped.formatted(date: .omitted, time: .shortened)
                    )
                }
            }
        }
        .navigationTitle(experience.titleUnwrapped)
        .observeExperienceTimeline(experience)
    }
}

// A full screen map whose selected place shows what happened there in a sheet, like a place card in Maps. The sheet
// is hidden to open something from it, and comes back with the map.
private struct PlacesMap<Controls: View, Details: View>: View {
    let places: [IngestionMapPlace]
    let style: IngestionMapStyle
    @ViewBuilder let controls: Controls
    // Sections about a place
    @ViewBuilder let details: (IngestionMapPlace, _ open: @escaping (GlobalNavigationDestination) -> Void) -> Details

    @State private var position = MapCameraPosition.automatic
    @State private var visibleRegion: MKCoordinateRegion?
    // The zoom the pins are merged for
    @State private var metersPerPoint: Double?
    @State private var selectedID: String?
    @State private var isAway = false
    @State private var detent = PresentationDetent.medium

    // Low enough to only show the place's name, so more of the map shows
    private static var collapsed: PresentationDetent { .height(72) }

    var body: some View {
        // A pin for several places at this zoom shows them all
        let selected = style == .pins && selectedID != nil
            ? IngestionMapPlace.pins(of: places, metersPerPoint: metersPerPoint).first { $0.id == selectedID }
            ?? places.first { $0.id == selectedID }
            : nil
        IngestionMap(places: places, style: style, position: $position, selection: $selectedID) { region, metersPerPoint in
            visibleRegion = region
            self.metersPerPoint = metersPerPoint
        }
        .ignoresSafeArea(edges: .bottom)
        .safeAreaInset(edge: .top) {
            if Controls.self != EmptyView.self {
                controls
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .background(.bar)
            }
        }
        .overlay {
            if places.isEmpty {
                ContentUnavailableView(
                    "No Locations",
                    systemImage: "map",
                    description: Text("Ingestions with a location on the map appear here.")
                )
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                .padding()
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        // The sheet covers the tab bar, which would show through it
        .toolbar(selected != nil && !isAway ? .hidden : .automatic, for: .tabBar)
        .sheet(isPresented: Binding {
            selected != nil && !isAway
        } set: { isPresented in
            if !isPresented, !isAway {
                selectedID = nil
            }
        }) {
            if let selected {
                PlaceSheet(place: selected, close: { selectedID = nil }) {
                    details(selected, open)
                }
                .presentationDetents([Self.collapsed, .medium, .large], selection: $detent)
                // The map stays usable, so another pin can be chosen
                .presentationBackgroundInteraction(.enabled(upThrough: .medium))
                .presentationContentInteraction(.scrolls)
            }
        }
        .onAppear {
            isAway = false
            if position == .automatic {
                position = .fitting(places)
            }
        }
        .onDisappear {
            isAway = true
        }
        // A new time range or other changes show all places again
        .onChange(of: places.map(\.id)) { _, ids in
            withAnimation {
                position = .fitting(places)
            }
            if let selectedID, !ids.contains(selectedID) {
                self.selectedID = nil
            }
        }
        .onChange(of: selectedID) { _, id in
            if let place = places.first(where: { $0.id == id }) {
                // Each place opens at half height
                if detent == Self.collapsed {
                    detent = .medium
                }
                keepVisible(place)
            }
        }
    }

    // Moves the map so that the place isn't under the sheet, which covers about the lower half
    private func keepVisible(_ place: IngestionMapPlace) {
        guard let region = visibleRegion else { return }
        let top = region.center.latitude + region.span.latitudeDelta / 2
        let share = (top - place.coordinate.latitude) / region.span.latitudeDelta
        guard share > 0.4 else { return }
        let center = CLLocationCoordinate2D(
            latitude: place.coordinate.latitude - 0.2 * region.span.latitudeDelta,
            longitude: place.coordinate.longitude
        )
        withAnimation {
            position = .region(MKCoordinateRegion(center: center, span: region.span))
        }
    }

    private func open(_ destination: GlobalNavigationDestination) {
        isAway = true
        Navigator.shared.openInCurrentTab(destination)
    }
}

private struct PlaceSheet<Details: View>: View {
    let place: IngestionMapPlace
    let close: () -> Void
    @ViewBuilder let details: Details

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button(action: place.openInMaps) {
                        Label("Open in Maps", systemImage: "map")
                    }
                }
                details
            }
            .navigationTitle(place.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .closeAction) {
                    CloseButton(action: close)
                }
            }
        }
    }
}

private struct PlaceDetailRow: View {
    let color: Color
    let title: String
    let subtitle: String?
    let date: String?
    var opens = false

    var body: some View {
        HStack(spacing: 12) {
            Circle().fill(color).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if let date {
                Text(date).font(.subheadline).foregroundStyle(.secondary)
            }
            if opens {
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
    }
}
