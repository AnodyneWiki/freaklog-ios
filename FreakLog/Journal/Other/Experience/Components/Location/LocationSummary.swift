import CoreLocation
import Foundation

// The areas a coordinate lies in, from reverse geocoding, from the smallest to the largest
struct PlaceArea: Codable, Hashable {
    var subLocality: String?
    var locality: String?
    var administrativeArea: String?
    var country: String?
}

// Names where an experience took place from the locations of its ingestions: the place itself when they are all
// at one, else the smallest area that holds all of them (neighborhood, city, region, country).
enum LocationSummary {
    // Coordinates are compared to about a meter
    struct Coordinate: Hashable {
        let latitude: Double
        let longitude: Double

        init(latitude: Double, longitude: Double) {
            self.latitude = (latitude * 100_000).rounded() / 100_000
            self.longitude = (longitude * 100_000).rounded() / 100_000
        }

        func distance(to other: Coordinate) -> CLLocationDistance {
            CLLocation(latitude: latitude, longitude: longitude)
                .distance(from: CLLocation(latitude: other.latitude, longitude: other.longitude))
        }
    }

    // The locations of one name, with how many ingestions were there
    struct Place: Hashable {
        let name: String
        var coordinates: [Coordinate]
        var count: Int
    }

    // Places this close together are the same spot, e.g. the same address picked twice
    static let sameSpotDistance: CLLocationDistance = 75

    // Locations with the same name (ignoring case) are one place; the most used come first, then the earliest
    static func places(from locations: [some LocationValue]) -> [Place] {
        var places: [Place] = []
        var indices: [String: Int] = [:]
        for location in locations {
            let name = location.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            let key = name.lowercased()
            let index = indices[key] ?? {
                places.append(Place(name: name, coordinates: [], count: 0))
                indices[key] = places.count - 1
                return places.count - 1
            }()
            places[index].count += 1
            if let latitude = location.latitude, let longitude = location.longitude {
                let coordinate = Coordinate(latitude: latitude, longitude: longitude)
                if !places[index].coordinates.contains(coordinate) {
                    places[index].coordinates.append(coordinate)
                }
            }
        }
        return places.enumerated()
            .sorted { $0.element.count != $1.element.count ? $0.element.count > $1.element.count : $0.offset < $1.offset }
            .map(\.element)
    }

    // The coordinates whose areas could name the places: none when they are one place or one spot,
    // or when a place has no coordinates, as its area is unknown
    static func coordinatesNeedingAreas(for places: [Place]) -> [Coordinate] {
        guard places.count > 1, places.allSatisfy({ !$0.coordinates.isEmpty }) else { return [] }
        let coordinates = places.flatMap(\.coordinates)
        return isOneSpot(coordinates) ? [] : coordinates
    }

    static func name(for places: [Place], areas: [Coordinate: PlaceArea]) -> String? {
        guard let first = places.first else { return nil }
        guard places.count > 1 else { return first.name }
        let coordinates = places.flatMap(\.coordinates)
        if places.allSatisfy({ !$0.coordinates.isEmpty }) {
            if isOneSpot(coordinates) {
                return first.name
            }
            let placeAreas = coordinates.compactMap { areas[$0] }
            if placeAreas.count == coordinates.count, let name = sharedAreaName(of: placeAreas) {
                return name
            }
        }
        return listName(of: places)
    }

    // The smallest area all share. Two cities are named rather than the region or country they share.
    static func sharedAreaName(of areas: [PlaceArea]) -> String? {
        func shared(_ keyPath: KeyPath<PlaceArea, String?>) -> String? {
            let values = areas.map { $0[keyPath: keyPath]?.trimmingCharacters(in: .whitespaces) ?? "" }
            guard let first = values.first, !first.isEmpty,
                  values.allSatisfy({ $0.caseInsensitiveCompare(first) == .orderedSame })
            else { return nil }
            return first
        }
        let locality = shared(\.locality)
        if let subLocality = shared(\.subLocality) {
            guard let locality, locality.caseInsensitiveCompare(subLocality) != .orderedSame else { return subLocality }
            return "\(subLocality), \(locality)"
        }
        if let locality {
            return locality
        }
        var localities: [String] = []
        for locality in areas.compactMap(\.locality)
            where !localities.contains(where: { $0.caseInsensitiveCompare(locality) == .orderedSame }) {
            localities.append(locality)
        }
        if localities.count == 2, areas.allSatisfy({ $0.locality != nil }) {
            return localities.formatted(.list(type: .and))
        }
        return shared(\.administrativeArea) ?? shared(\.country)
    }

    private static func listName(of places: [Place]) -> String {
        if places.count == 2 {
            return places.map(\.name).formatted(.list(type: .and))
        }
        return "\(places[0].name) and \(places.count - 1) other places"
    }

    private static func isOneSpot(_ coordinates: [Coordinate]) -> Bool {
        coordinates.allSatisfy { coordinate in
            coordinates.allSatisfy { coordinate.distance(to: $0) <= sameSpotDistance }
        }
    }
}
