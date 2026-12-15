import MapKit
import SwiftUI

// Which ingestions a map shows: all of one experience
enum IngestionMapScope: Hashable {
    case experience(Experience)
}

struct IngestionMapScreen: View {
    let scope: IngestionMapScope

    var body: some View {
        Group {
            switch scope {
            case let .experience(experience):
                ExperienceMapScreen(experience: experience)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ExperienceMapScreen: View {
    @ObservedObject var experience: Experience

    var body: some View {
        PlacesMap(places: IngestionMapPlace.places(from: experience.ingestionsSorted)) { place in
            ForEach(place.ingestions) { ingestion in
                PlaceDetailRow(
                    color: ingestion.substanceColor.swiftUIColor,
                    title: PersistenceController.shared.displayName(for: ingestion.substanceNameUnwrapped),
                    subtitle: ingestion.isMine ? nil : ingestion.consumerNameUnwrapped,
                    date: ingestion.timeUnwrapped.formatted(date: .omitted, time: .shortened)
                )
            }
        }
        .navigationTitle(experience.titleUnwrapped)
        .observeExperienceTimeline(experience)
    }
}

// A full screen map whose selected place shows what happened there
private struct PlacesMap<Details: View>: View {
    let places: [IngestionMapPlace]
    @ViewBuilder let details: (IngestionMapPlace) -> Details

    @State private var position = MapCameraPosition.automatic
    @State private var selectedID: String?

    var body: some View {
        let selected = places.first { $0.id == selectedID }
        IngestionMap(places: places, position: $position, selection: $selectedID)
            .ignoresSafeArea(edges: .bottom)
            .safeAreaInset(edge: .bottom) {
                if let selected {
                    PlaceCard(place: selected, close: { selectedID = nil }) {
                        details(selected)
                    }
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
            .onAppear {
                position = .fitting(places)
            }
            // Changed places are all shown again
            .onChange(of: places.map(\.id)) { _, ids in
                withAnimation {
                    position = .fitting(places)
                }
                if let selectedID, !ids.contains(selectedID) {
                    self.selectedID = nil
                }
            }
    }
}

private struct PlaceCard<Details: View>: View {
    let place: IngestionMapPlace
    let close: () -> Void
    @ViewBuilder let details: Details

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name).font(.headline)
                    let count = place.ingestions.count
                    Text(count == 1 ? "1 ingestion" : "\(count) ingestions")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(action: place.openInMaps) {
                    Label("Open in Maps", systemImage: "arrow.up.forward.app")
                        .labelStyle(.iconOnly)
                }
                Button(action: close) {
                    Label("Close", systemImage: "xmark.circle.fill")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                }
            }
            .font(.title3)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    details
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 220)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding()
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding()
    }
}

private struct PlaceDetailRow: View {
    let color: Color
    let title: String
    let subtitle: String?
    let date: String

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(color).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(.primary)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            Spacer()
            Text(date).font(.footnote).foregroundStyle(.secondary)
        }
    }
}
