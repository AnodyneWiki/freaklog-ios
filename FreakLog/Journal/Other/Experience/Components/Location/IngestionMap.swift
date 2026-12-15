import MapKit
import SwiftUI

// The ingestions at one spot, shown as one pin or one patch of heat
struct IngestionMapPlace: Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    // The name most of its ingestions' locations have
    let name: String
    // Earliest first
    let ingestions: [Ingestion]
    // The color of the substance taken most often there
    let color: Color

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
                ingestions: ingestions,
                color: (mostCommon(ingestions.map(\.substanceColor)) ?? .fallback).swiftUIColor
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

    // Redraws the heatmap while the map moves
    @State private var cameraChangeCount = 0

    var body: some View {
        MapReader { proxy in
            Map(position: $position, interactionModes: isInteractive ? .all : [], selection: selection) {
                if style == .pins {
                    ForEach(places) { place in
                        if place.ingestions.count > 1 {
                            Marker(place.name, monogram: Text(place.ingestions.count, format: .number), coordinate: place.coordinate)
                                .tint(place.color)
                                .tag(place.id)
                        } else {
                            Marker(place.name, systemImage: "pills.fill", coordinate: place.coordinate)
                                .tint(place.color)
                                .tag(place.id)
                        }
                    }
                }
            }
            .mapStyle(style == .heatmap ? .standard(emphasis: .muted, pointsOfInterest: .excludingAll) : .standard)
            .onMapCameraChange(frequency: .continuous) {
                if style == .heatmap {
                    cameraChangeCount += 1
                }
            }
            .overlay {
                if style == .heatmap {
                    HeatmapLayer(places: places, proxy: proxy, cameraChangeCount: cameraChangeCount)
                        .allowsHitTesting(false)
                }
            }
        }
    }
}

// A warm patch around each place, larger and stronger the more ingestions were there.
// Patches that overlap on screen add up, so zooming out shows where most ingestions were.
private struct HeatmapLayer: View {
    let places: [IngestionMapPlace]
    let proxy: MapProxy
    // Only read so that moving the map draws again
    let cameraChangeCount: Int

    var body: some View {
        let largest = Double(places.map(\.ingestions.count).max() ?? 1)
        Canvas { context, _ in
            _ = cameraChangeCount
            for place in places {
                guard let center = proxy.convert(place.coordinate, to: .local) else { continue }
                let weight = largest > 1 ? log(Double(place.ingestions.count)) / log(largest) : 1
                let intensity = 0.45 + 0.55 * weight
                let radius = 18 + 22 * weight
                let gradient = Gradient(stops: [
                    .init(color: .red.opacity(0.85 * intensity), location: 0),
                    .init(color: .orange.opacity(0.6 * intensity), location: 0.35),
                    .init(color: .yellow.opacity(0.3 * intensity), location: 0.7),
                    .init(color: .yellow.opacity(0), location: 1),
                ])
                let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                context.fill(
                    Path(ellipseIn: rect),
                    with: .radialGradient(gradient, center: center, startRadius: 0, endRadius: radius)
                )
            }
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
