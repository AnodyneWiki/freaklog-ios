import MapKit
import SwiftUI

// The ingestions at one spot, shown as a pin or as heat
struct IngestionMapPlace: Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    // The name most of its ingestions' locations have
    let name: String
    // Earliest first
    let ingestions: [Ingestion]

    // Ingestions within about ten meters are at one spot. Locations without coordinates aren't on the map.
    static func places(from ingestions: [Ingestion]) -> [IngestionMapPlace] {
        var groups: [String: [Ingestion]] = [:]
        var order: [String] = []
        for ingestion in ingestions.sorted(by: { $0.timeUnwrapped < $1.timeUnwrapped }) {
            guard let latitude = ingestion.location?.latitudeUnwrapped,
                  let longitude = ingestion.location?.longitudeUnwrapped
            else { continue }
            let id = String(format: "%.4f,%.4f", latitude, longitude)
            if groups[id] == nil {
                order.append(id)
            }
            groups[id, default: []].append(ingestion)
        }
        return order.compactMap { id in
            guard let ingestions = groups[id], let location = ingestions.first?.location,
                  let latitude = location.latitudeUnwrapped, let longitude = location.longitudeUnwrapped
            else { return nil }
            return IngestionMapPlace(
                id: id,
                coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                name: mostCommon(ingestions.compactMap { $0.location?.nameUnwrapped }) ?? location.nameUnwrapped,
                ingestions: ingestions
            )
        }
    }

    func openInMaps() {
        let mapItem = MKMapItem(placemark: MKPlacemark(coordinate: coordinate))
        mapItem.name = name
        mapItem.openInMaps()
    }

    // Ties go to the earliest
    private static func mostCommon<Value: Hashable>(_ values: [Value]) -> Value? {
        var counts: [Value: Int] = [:]
        for value in values {
            counts[value, default: 0] += 1
        }
        return values.max { counts[$0, default: 0] < counts[$1, default: 0] }
    }
}

enum IngestionMapStyle: String, CaseIterable, Identifiable {
    case pins
    case heatmap

    var id: Self { self }

    var title: String {
        switch self {
        case .pins: "Pins"
        case .heatmap: "Heatmap"
        }
    }
}

extension MKCoordinateRegion {
    // All coordinates with a margin, and at least a few streets around a single one
    init?(fitting coordinates: [CLLocationCoordinate2D]) {
        guard let first = coordinates.first else { return nil }
        var minLatitude = first.latitude, maxLatitude = first.latitude
        var minLongitude = first.longitude, maxLongitude = first.longitude
        for coordinate in coordinates {
            minLatitude = min(minLatitude, coordinate.latitude)
            maxLatitude = max(maxLatitude, coordinate.latitude)
            minLongitude = min(minLongitude, coordinate.longitude)
            maxLongitude = max(maxLongitude, coordinate.longitude)
        }
        self.init(
            center: CLLocationCoordinate2D(latitude: (minLatitude + maxLatitude) / 2, longitude: (minLongitude + maxLongitude) / 2),
            span: MKCoordinateSpan(
                latitudeDelta: min(180, max(0.01, (maxLatitude - minLatitude) * 1.4)),
                longitudeDelta: min(360, max(0.01, (maxLongitude - minLongitude) * 1.4))
            )
        )
    }
}

extension MapCameraPosition {
    static func fitting(_ places: [IngestionMapPlace]) -> MapCameraPosition {
        MKCoordinateRegion(fitting: places.map(\.coordinate)).map { .region($0) } ?? .automatic
    }
}

// Places as pins, which can be selected, or as a heatmap of how many ingestions were at each
struct IngestionMap: View {
    let places: [IngestionMapPlace]
    var style: IngestionMapStyle = .pins
    @Binding var position: MapCameraPosition
    var selection: Binding<String?> = .constant(nil)
    var isInteractive = true
    // Where the pins are after they stopped moving
    var onRegionChange: (MKCoordinateRegion) -> Void = { _ in }

    // Where the pins were when they last stopped moving, so the heatmap starts there
    @State private var pinsCamera: MapCamera?

    var body: some View {
        switch style {
        case .pins:
            Map(position: $position, interactionModes: isInteractive ? .all : [], selection: selection) {
                ForEach(places) { place in
                    Marker(place.name, coordinate: place.coordinate)
                        .tint(Color.accentColor)
                        .tag(place.id)
                }
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                pinsCamera = context.camera
                onRegionChange(context.region)
            }
        case .heatmap:
            HeatmapMapView(
                places: places,
                position: $position,
                startCamera: position.positionedByUser ? pinsCamera : nil,
                isInteractive: isInteractive
            )
            // Under the bars, like Map
            .ignoresSafeArea()
        }
    }
}

// A small map of places that can't be moved, for a list row that opens the full map
struct IngestionMapPreview: View {
    let places: [IngestionMapPlace]
    var style: IngestionMapStyle = .pins

    var body: some View {
        IngestionMap(places: places, style: style, position: .constant(.fitting(places)), isInteractive: false)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
