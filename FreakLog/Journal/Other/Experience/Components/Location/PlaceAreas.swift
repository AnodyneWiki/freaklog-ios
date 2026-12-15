@preconcurrency import CoreLocation
import Foundation
import SwiftUI

// The areas of coordinates, reverse geocoded one at a time and kept on disk, so naming where experiences took place
// only goes online for places that weren't looked up before. Areas are kept per 100 meters or so.
final class PlaceAreas: @unchecked Sendable {
    static let shared = PlaceAreas()

    private struct File: Codable {
        let locale: String
        var areas: [String: PlaceArea]
    }

    private let lock = NSLock()
    private var file: File?
    private let fileURL: URL?
    private let lookup = Lookup()

    init(fileURL: URL? = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
        .appendingPathComponent("PlaceAreas.json")) {
        self.fileURL = fileURL
    }

    func cachedAreas(for coordinates: [LocationSummary.Coordinate]) -> [LocationSummary.Coordinate: PlaceArea] {
        lock.lock()
        defer { lock.unlock() }
        let areas = loadedFile().areas
        var result: [LocationSummary.Coordinate: PlaceArea] = [:]
        for coordinate in coordinates {
            result[coordinate] = areas[Self.key(for: coordinate)]
        }
        return result
    }

    // Looks up the areas that aren't cached; those that fail (e.g. offline) are left out
    func areas(for coordinates: [LocationSummary.Coordinate]) async -> [LocationSummary.Coordinate: PlaceArea] {
        var result = cachedAreas(for: coordinates)
        for coordinate in coordinates where result[coordinate] == nil {
            guard !Task.isCancelled else { break }
            if let area = await lookup.area(at: coordinate) {
                remember(area, for: coordinate)
                result[coordinate] = area
            }
        }
        return result
    }

    // Placemarks found while picking a location, so their areas needn't be looked up again
    func remember(_ placemark: CLPlacemark) {
        guard let location = placemark.location else { return }
        let coordinate = LocationSummary.Coordinate(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude
        )
        remember(PlaceArea(placemark), for: coordinate)
    }

    private func remember(_ area: PlaceArea, for coordinate: LocationSummary.Coordinate) {
        lock.lock()
        var file = loadedFile()
        file.areas[Self.key(for: coordinate)] = area
        self.file = file
        lock.unlock()
        guard let fileURL, let data = try? JSONEncoder().encode(file) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    // Area names are in the language of the device, so a change of language starts over
    private func loadedFile() -> File {
        if let file {
            return file
        }
        let locale = Locale.current.identifier
        var loaded = File(locale: locale, areas: [:])
        if let fileURL, let data = try? Data(contentsOf: fileURL),
           let saved = try? JSONDecoder().decode(File.self, from: data), saved.locale == locale {
            loaded = saved
        }
        file = loaded
        return loaded
    }

    private static func key(for coordinate: LocationSummary.Coordinate) -> String {
        String(format: "%.3f,%.3f", coordinate.latitude, coordinate.longitude)
    }

    // One request at a time, as a geocoder runs only one and requests are limited per app.
    // After a network error (also returned when the limit is reached) it waits a minute before trying again.
    private actor Lookup {
        private var previous: Task<PlaceArea?, Never>?
        private var pausedUntil = Date.distantPast

        func area(at coordinate: LocationSummary.Coordinate) async -> PlaceArea? {
            let before = previous
            let task = Task { [weak self] () -> PlaceArea? in
                _ = await before?.value
                return await self?.geocode(coordinate)
            }
            previous = task
            return await task.value
        }

        private func geocode(_ coordinate: LocationSummary.Coordinate) async -> PlaceArea? {
            guard pausedUntil < .now else { return nil }
            let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            do {
                let placemark = try await CLGeocoder().reverseGeocodeLocation(location).first
                return placemark.map(PlaceArea.init) ?? PlaceArea()
            } catch let error as CLError where error.code == .geocodeFoundNoResult {
                return PlaceArea()
            } catch {
                pausedUntil = Date.now.addingTimeInterval(60)
                return nil
            }
        }
    }
}

extension PlaceArea {
    init(_ placemark: CLPlacemark) {
        self.init(
            subLocality: placemark.subLocality,
            locality: placemark.locality,
            administrativeArea: placemark.administrativeArea,
            country: placemark.country
        )
    }
}

// Shows the name of where an experience took place, looking up the areas of its places when they aren't one spot
struct LocationSummaryReader<Content: View>: View {
    let places: [LocationSummary.Place]
    @ViewBuilder let content: (String?) -> Content

    @State private var lookedUp: [LocationSummary.Coordinate: PlaceArea] = [:]

    var body: some View {
        let needed = LocationSummary.coordinatesNeedingAreas(for: places)
        let areas = PlaceAreas.shared.cachedAreas(for: needed).merging(lookedUp) { cached, _ in cached }
        content(LocationSummary.name(for: places, areas: areas))
            .task(id: needed) {
                guard needed.contains(where: { areas[$0] == nil }) else { return }
                lookedUp = await PlaceAreas.shared.areas(for: needed)
            }
    }
}
