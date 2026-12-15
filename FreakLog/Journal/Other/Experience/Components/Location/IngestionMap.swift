import MapKit
import SwiftUI

// The ingestions at one spot, shown as a pin or as heat
struct IngestionMapPlace: Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    // The name most of its ingestions' locations have
    let name: String
    // Its substances' colors blended, each as often as it was taken there
    let color: SubstanceColor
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
                ingestions: ingestions
            )
        }
    }

    // Named and colored after its ingestions
    init(id: String, coordinate: CLLocationCoordinate2D, ingestions: [Ingestion]) {
        self.id = id
        self.coordinate = coordinate
        self.ingestions = ingestions
        name = Self.mostCommon(ingestions.compactMap { $0.location?.nameUnwrapped }) ?? ""
        color = SubstanceColor.blend(ingestions.map(\.substanceColor)) ?? .fallback
    }

    // How close pins may come on screen before they become one, so that pins for one address with slightly
    // different coordinates don't stack. Zoomed in far enough, every place has its own pin.
    static let pinMergeDistance: Double = 14
    // Zoomed out, only places this close become one pin, so a city's places don't all disappear into one
    static let pinMergeMeters: CLLocationDistance = LocationSummary.sameSpotDistance

    // The places as pins at a zoom: places whose pins would nearly cover each other become one, at the place with
    // the most ingestions, with its id
    static func pins(of places: [IngestionMapPlace], metersPerPoint: Double?) -> [IngestionMapPlace] {
        pins(of: places, groups: pinGroups(of: places, metersPerPoint: metersPerPoint))
    }

    // Which places share a pin at a zoom, as indices in the places, the one the pin is at first
    static func pinGroups(of places: [IngestionMapPlace], metersPerPoint: Double?) -> [[Int]] {
        guard let metersPerPoint, places.count > 1 else { return places.indices.map { [$0] } }
        return merged(
            places.map(\.coordinate),
            weights: places.map(\.ingestions.count),
            within: min(pinMergeDistance * metersPerPoint, pinMergeMeters)
        )
    }

    // How many places there are when ones that share a pin zoomed out count once, so one address isn't counted for
    // each of its slightly different coordinates
    static func count(of places: [IngestionMapPlace]) -> Int {
        pinGroups(of: places, metersPerPoint: .infinity).count
    }

    static func pins(of places: [IngestionMapPlace], groups: [[Int]]) -> [IngestionMapPlace] {
        groups.map { group in
            guard group.count > 1 else { return places[group[0]] }
            let main = places[group[0]]
            return IngestionMapPlace(
                id: main.id,
                coordinate: main.coordinate,
                ingestions: group.flatMap { places[$0].ingestions }.sorted { $0.timeUnwrapped < $1.timeUnwrapped }
            )
        }
    }

    // Groups of indices of coordinates within the distance of the one with the most weight, which comes first in its
    // group; the groups are in the order of their earliest coordinate
    static func merged(
        _ coordinates: [CLLocationCoordinate2D],
        weights: [Int],
        within distance: CLLocationDistance
    ) -> [[Int]] {
        let order = coordinates.indices.sorted { weights[$0] != weights[$1] ? weights[$0] > weights[$1] : $0 < $1 }
        var isTaken = [Bool](repeating: false, count: coordinates.count)
        var groups: [[Int]] = []
        for index in order where !isTaken[index] {
            isTaken[index] = true
            var group = [index]
            for other in order where !isTaken[other] && meters(coordinates[index], coordinates[other]) <= distance {
                isTaken[other] = true
                group.append(other)
            }
            groups.append(group)
        }
        return groups.sorted { $0.min() ?? 0 < $1.min() ?? 0 }
    }

    // Close enough for distances of a few kilometers
    private static func meters(_ first: CLLocationCoordinate2D, _ second: CLLocationCoordinate2D) -> CLLocationDistance {
        let metersPerDegree = 111_320.0
        let dy = (first.latitude - second.latitude) * metersPerDegree
        let dx = (first.longitude - second.longitude) * metersPerDegree * cos(first.latitude * .pi / 180)
        return (dx * dx + dy * dy).squareRoot()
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
    // Where the pins are after they stopped moving, and the meters one point on screen covers there
    var onCameraChange: (_ region: MKCoordinateRegion, _ metersPerPoint: Double) -> Void = { _, _ in }

    // Where the pins were when they last stopped moving, so the heatmap starts there
    @State private var pinsCamera: MapCamera?
    // Which places share a pin at the map's zoom, worked out while it moves; the pins only change with them
    @State private var groups: [[Int]]?
    @State private var pins: [IngestionMapPlace] = []
    @State private var width: Double = 0

    var body: some View {
        switch style {
        case .pins:
            Map(position: $position, interactionModes: isInteractive ? .all : [], selection: selection) {
                ForEach(groups == nil ? places : pins) { place in
                    Marker(place.name, coordinate: place.coordinate)
                        .tint(place.color.swiftUIColor)
                        .tag(place.id)
                }
            }
            .onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
            .onMapCameraChange(frequency: .continuous) { context in
                guard width > 0 else { return }
                updatePins(metersPerPoint: metersPerPoint(context))
            }
            .onMapCameraChange(frequency: .onEnd) { context in
                pinsCamera = context.camera
                guard width > 0 else { return }
                onCameraChange(context.region, metersPerPoint(context))
            }
            .onChange(of: places.map(\.id)) {
                groups = nil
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

    private func metersPerPoint(_ context: MapCameraUpdateContext) -> Double {
        context.rect.width / width * MKMetersPerMapPointAtLatitude(context.region.center.latitude)
    }

    private func updatePins(metersPerPoint: Double) {
        let groups = IngestionMapPlace.pinGroups(of: places, metersPerPoint: metersPerPoint)
        guard groups != self.groups else { return }
        self.groups = groups
        pins = IngestionMapPlace.pins(of: places, groups: groups)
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
