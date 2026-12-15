import MapKit
import SwiftUI

// The ingestions at one spot, shown as one pin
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

// Places as pins, which can be selected
struct IngestionMap: View {
    let places: [IngestionMapPlace]
    @Binding var position: MapCameraPosition
    var selection: Binding<String?> = .constant(nil)
    var isInteractive = true

    var body: some View {
        Map(position: $position, interactionModes: isInteractive ? .all : [], selection: selection) {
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
}

// A small map of places that can't be moved, for a list row that opens the full map
struct IngestionMapPreview: View {
    let places: [IngestionMapPlace]

    var body: some View {
        IngestionMap(places: places, position: .constant(.fitting(places)), isInteractive: false)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
