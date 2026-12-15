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
    @State private var timeRange = TimeRange.all

    var body: some View {
        let ingestions = locations.compactMap(\.ingestion)
        let interval = timeRange.interval(earliest: ingestions.map(\.timeUnwrapped).min())
        let places = IngestionMapPlace.places(from: ingestions.filter { interval.contains($0.timeUnwrapped) })
        PlacesMap(places: places, style: style) {
            MapControls(style: $style, timeRange: $timeRange, interval: interval)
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
        // The map speaks for itself
        .toolbarTitleDisplayMode(.inline)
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
        let isSheetShown = selected != nil && !isAway
        ZStack(alignment: .bottomTrailing) {
            IngestionMap(places: places, style: style, position: $position, selection: $selectedID) { region, metersPerPoint in
                visibleRegion = region
                self.metersPerPoint = metersPerPoint
            }
            .ignoresSafeArea()
            // In the corner above the tab bar, like the buttons of Maps; the place sheet covers them
            if !isSheetShown {
                // Lined up with the tab bar's search button
                controls
                    .padding(.bottom, 24)
                    .padding(.trailing, 21)
                    .transition(.opacity)
            }
        }
        .animation(.default, value: isSheetShown)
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
        .toolbar(isSheetShown ? .hidden : .automatic, for: .tabBar)
        .sheet(isPresented: Binding {
            isSheetShown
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
        // A new time range keeps the map where it is; only a map that had nothing to show fits the places
        .onChange(of: places.map(\.id)) { _, ids in
            if position == .automatic {
                withAnimation {
                    position = .fitting(places)
                }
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

// The map style and the time range, floating over the map in the corner like the buttons of Maps
private struct MapControls: View {
    @Binding var style: IngestionMapStyle
    @Binding var timeRange: TimeRange
    // What is shown now, to start choosing dates from
    let interval: DateInterval

    @State private var isChoosingDates = false

    // The size of the buttons of Maps, above the 44 point minimum
    private static let width: CGFloat = 48
    private static let rowHeight: CGFloat = 48

    var body: some View {
        VStack(spacing: 0) {
            styleButton
            Divider()
                .frame(width: Self.width - 20)
            timeRangeMenu
        }
        .frame(width: Self.width)
        .modifier(MapControlsBackground())
        .sheet(isPresented: $isChoosingDates) {
            ChooseDatesScreen(interval: interval) { range in
                withAnimation { timeRange = range }
            }
        }
    }

    // Switches between pins and the heatmap, showing which one is on
    private var styleButton: some View {
        Button {
            style = style == .pins ? .heatmap : .pins
        } label: {
            Image(systemName: style.systemImage)
                .font(.title3)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: Self.width, height: Self.rowHeight)
                .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .accessibilityLabel("Map Style")
        .accessibilityValue(style.title)
        .accessibilityHint(style == .pins ? "Shows the heatmap" : "Shows the pins")
    }

    private var timeRangeMenu: some View {
        Menu {
            Picker("Time Range", selection: presetSelection) {
                ForEach(TimeRange.presets, id: \.self) { range in
                    Text(range.title).tag(Optional(range))
                }
            }
            Button("Choose Months…", systemImage: "calendar") {
                isChoosingDates = true
            }
        } label: {
            Group {
                if timeRange.isCustom {
                    Image(systemName: "calendar")
                        .font(.title3)
                } else {
                    Text(timeRange.label)
                        .font(.subheadline.weight(.semibold))
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                }
            }
            .frame(width: Self.width, height: Self.rowHeight)
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .accessibilityLabel("Time Range")
        .accessibilityValue(timeRange.title)
    }

    // Chosen dates select no preset
    private var presetSelection: Binding<TimeRange?> {
        Binding {
            timeRange.isCustom ? nil : timeRange
        } set: { range in
            if let range {
                withAnimation { timeRange = range }
            }
        }
    }
}

// One glass capsule on iOS 26, tinted slightly with the accent color like the tab bar beside it; a material capsule with a
// shadow before
private struct MapControlsBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.tint(.accentColor.opacity(0.25)).interactive(), in: .capsule)
        } else {
            content
                .background(.regularMaterial, in: Capsule())
                .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
        }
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
