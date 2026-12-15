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
        pinGroups(of: places, within: metersPerPoint.map(pinMergeMeters(metersPerPoint:)))
    }

    static func pinGroups(of places: [IngestionMapPlace], within distance: CLLocationDistance?) -> [[Int]] {
        guard let distance, places.count > 1 else { return places.indices.map { [$0] } }
        return merged(places.map(\.coordinate), weights: places.map(\.ingestions.count), within: distance)
    }

    // How close places sharing a pin are at a zoom
    static func pinMergeMeters(metersPerPoint: Double) -> CLLocationDistance {
        min(pinMergeDistance * metersPerPoint, pinMergeMeters)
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
        guard distance > 0 else { return coordinates.indices.map { [$0] } }
        var rank = [Int](repeating: 0, count: coordinates.count)
        for (position, index) in order.enumerated() {
            rank[index] = position
        }
        // In meters east and north, close enough for distances of a few kilometers, in cells as large as the distance
        // so only neighboring cells need to be looked at
        let metersPerDegree = 111_320.0
        let positions = coordinates.map { coordinate in
            SIMD2(coordinate.longitude * metersPerDegree * cos(coordinate.latitude * .pi / 180), coordinate.latitude * metersPerDegree)
        }
        func cell(_ position: SIMD2<Double>) -> SIMD2<Int> {
            SIMD2(Int((position.x / distance).rounded(.down)), Int((position.y / distance).rounded(.down)))
        }
        var cells: [SIMD2<Int>: [Int]] = [:]
        for index in coordinates.indices {
            cells[cell(positions[index]), default: []].append(index)
        }
        var isTaken = [Bool](repeating: false, count: coordinates.count)
        var groups: [[Int]] = []
        for index in order where !isTaken[index] {
            isTaken[index] = true
            let center = cell(positions[index])
            var others: [Int] = []
            for dx in -1 ... 1 {
                for dy in -1 ... 1 {
                    for other in cells[center &+ SIMD2(dx, dy)] ?? [] where !isTaken[other] {
                        let offset = positions[other] - positions[index]
                        if (offset * offset).sum() <= distance * distance {
                            others.append(other)
                        }
                    }
                }
            }
            for other in others {
                isTaken[other] = true
            }
            groups.append([index] + others.sorted { rank[$0] < rank[$1] })
        }
        return groups.sorted { $0.min() ?? 0 < $1.min() ?? 0 }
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

    var systemImage: String {
        switch self {
        case .pins: "mappin.and.ellipse"
        case .heatmap: "flame"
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

// Places as pins, which can be selected, or as a heatmap of how many ingestions were at each. Both are drawn on one
// muted MapKit map, so switching between them keeps the map where it is; SwiftUI's Map can't draw the heatmap.
struct IngestionMap: UIViewRepresentable {
    let places: [IngestionMapPlace]
    var style: IngestionMapStyle = .pins
    // Where to show: set it to move the map, and the map sets it to its camera after it was moved
    @Binding var position: MapCameraPosition
    var selection: Binding<String?> = .constant(nil)
    var isInteractive = true
    // Where the map is after it stopped moving, and the meters one point on screen covers there
    var onCameraChange: (_ region: MKCoordinateRegion, _ metersPerPoint: Double) -> Void = { _, _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> MKMapView {
        let mapView = MKMapView()
        let configuration = MKStandardMapConfiguration(emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        mapView.preferredConfiguration = configuration
        mapView.isUserInteractionEnabled = isInteractive
        mapView.showsCompass = isInteractive
        mapView.delegate = context.coordinator
        mapView.register(MKMarkerAnnotationView.self, forAnnotationViewWithReuseIdentifier: Coordinator.markerIdentifier)
        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        coordinator.show(places, style: style, in: mapView)
        coordinator.select(selection.wrappedValue, in: mapView)

        let target: Target? = if let camera = position.camera {
            .camera(camera)
        } else if let region = position.region {
            .region(region)
        } else {
            MKCoordinateRegion(fitting: places.map(\.coordinate)).map { .region($0) }
        }
        guard let target, target.key != coordinator.shownKey else { return }
        coordinator.shownKey = target.key
        let isAnimated = coordinator.hasShownTarget && context.transaction.animation != nil
        coordinator.hasShownTarget = true
        switch target {
        case let .camera(camera):
            mapView.setCamera(
                MKMapCamera(
                    lookingAtCenter: camera.centerCoordinate,
                    fromDistance: camera.distance,
                    pitch: camera.pitch,
                    heading: camera.heading
                ),
                animated: isAnimated
            )
        case let .region(region):
            mapView.setVisibleMapRect(MKMapRect(region), animated: isAnimated)
        }
    }

    enum Target {
        case camera(MapCamera)
        case region(MKCoordinateRegion)

        // To tell whether the map already shows it
        var key: String {
            switch self {
            case let .camera(camera):
                let center = camera.centerCoordinate
                return "camera \(center.latitude) \(center.longitude) \(camera.distance) \(camera.heading) \(camera.pitch)"
            case let .region(region):
                let center = region.center, span = region.span
                return "region \(center.latitude) \(center.longitude) \(span.latitudeDelta) \(span.longitudeDelta)"
            }
        }
    }

    // A pin: one place, or several that would cover each other at this zoom
    final class PlaceAnnotation: NSObject, MKAnnotation {
        let pin: IngestionMapPlace
        let coordinate: CLLocationCoordinate2D
        let title: String?

        init(_ pin: IngestionMapPlace) {
            self.pin = pin
            coordinate = pin.coordinate
            title = pin.name
        }

        // Pins look the same when this is
        var look: String {
            "\(pin.id) \(pin.name) \(pin.color.rawValue)"
        }
    }

    final class Coordinator: NSObject, MKMapViewDelegate {
        static let markerIdentifier = "place"

        var parent: IngestionMap?
        var shownKey: String?
        var hasShownTarget = false
        private let overlay = HeatmapOverlay()
        private let renderer: HeatmapRenderer
        private var places: [IngestionMapPlace] = []
        private var placeKeys: [String]?
        private var style: IngestionMapStyle?
        // The pins at the map's zoom; places are grouped again only when the distance they are grouped within changed
        // noticeably, and pins only change when the groups do
        private var groupedWithin: CLLocationDistance?
        private var groups: [[Int]]?
        private var annotations: [String: PlaceAnnotation] = [:]
        // While the map is changed to match the selection, so it isn't reported back
        private var isSelecting = false

        override init() {
            renderer = HeatmapRenderer(overlay: overlay)
        }

        func show(_ places: [IngestionMapPlace], style: IngestionMapStyle, in mapView: MKMapView) {
            let keys = places.map { "\($0.id) \($0.ingestions.count) \($0.color.rawValue)" }
            let placesChanged = keys != placeKeys
            if placesChanged {
                placeKeys = keys
                self.places = places
                renderer.setPoints(
                    IngestionHeatmap.points(of: places),
                    metersPerMapPoint: IngestionHeatmap.metersPerMapPoint(around: places)
                )
            }
            if style != self.style {
                self.style = style
                switch style {
                case .pins:
                    mapView.removeOverlay(overlay)
                    updatePins(in: mapView, force: true)
                case .heatmap:
                    mapView.removeAnnotations(Array(annotations.values))
                    annotations = [:]
                    mapView.addOverlay(overlay, level: .aboveRoads)
                }
            } else if placesChanged, style == .pins {
                updatePins(in: mapView, force: true)
            }
        }

        func select(_ id: String?, in mapView: MKMapView) {
            let selected = mapView.selectedAnnotations.compactMap { $0 as? PlaceAnnotation }.first
            guard selected?.pin.id != id else { return }
            isSelecting = true
            defer { isSelecting = false }
            if let id, let annotation = annotations[id] {
                mapView.selectAnnotation(annotation, animated: true)
            } else if let selected {
                mapView.deselectAnnotation(selected, animated: true)
            }
        }

        private func updatePins(in mapView: MKMapView, force: Bool = false) {
            guard style == .pins, mapView.bounds.width > 0 else { return }
            let distance = IngestionMapPlace.pinMergeMeters(metersPerPoint: metersPerPoint(of: mapView))
            if !force, let groupedWithin, abs(distance / groupedWithin - 1) < 0.05 {
                return
            }
            groupedWithin = distance
            let groups = IngestionMapPlace.pinGroups(of: places, within: distance)
            guard force || groups != self.groups else { return }
            self.groups = groups
            let pins = IngestionMapPlace.pins(of: places, groups: groups).map(PlaceAnnotation.init)
            // Only pins that changed are replaced, and the selected one stays selected
            let selectedID = (mapView.selectedAnnotations.first as? PlaceAnnotation)?.pin.id
            let wanted = Dictionary(pins.map { ($0.look, $0) }) { first, _ in first }
            let stale = annotations.values.filter { wanted[$0.look] == nil }
            let kept = Set(annotations.values.map(\.look))
            let added = pins.filter { !kept.contains($0.look) }
            mapView.removeAnnotations(stale)
            mapView.addAnnotations(added)
            annotations = Dictionary(
                pins.map { pin in (pin.pin.id, annotations[pin.pin.id].flatMap { $0.look == pin.look ? $0 : nil } ?? pin) }
            ) { first, _ in first }
            if let selectedID, let annotation = annotations[selectedID], !mapView.selectedAnnotations.contains(where: { $0 === annotation }) {
                isSelecting = true
                mapView.selectAnnotation(annotation, animated: false)
                isSelecting = false
            }
        }

        private func metersPerPoint(of mapView: MKMapView) -> Double {
            let rect = mapView.visibleMapRect
            return rect.width / mapView.bounds.width * MKMetersPerMapPointAtLatitude(rect.origin.coordinate.latitude)
        }

        func mapView(_: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            overlay === self.overlay ? renderer : MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            guard let annotation = annotation as? PlaceAnnotation else { return nil }
            let view = mapView.dequeueReusableAnnotationView(withIdentifier: Self.markerIdentifier, for: annotation)
            if let marker = view as? MKMarkerAnnotationView {
                marker.markerTintColor = Self.muted(UIColor(annotation.pin.color.swiftUIColor))
                // Every pin shows; they are grouped by the app, not hidden by MapKit
                marker.displayPriority = .required
                marker.titleVisibility = .adaptive
            }
            return view
        }

        // Toned down like the muted map, so the pins don't glare on it
        private static func muted(_ color: UIColor) -> UIColor {
            UIColor { traits in
                var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
                color.resolvedColor(with: traits).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
                return UIColor(hue: hue, saturation: saturation * 0.6, brightness: brightness * 0.82, alpha: alpha)
            }
        }

        func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
            updatePins(in: mapView)
        }

        func mapView(_: MKMapView, didSelect annotation: MKAnnotation) {
            guard !isSelecting, let annotation = annotation as? PlaceAnnotation else { return }
            let id = annotation.pin.id
            DispatchQueue.main.async { [parent] in
                parent?.selection.wrappedValue = id
            }
        }

        func mapView(_ mapView: MKMapView, didDeselect annotation: MKAnnotation) {
            guard !isSelecting, let annotation = annotation as? PlaceAnnotation else { return }
            let id = annotation.pin.id
            DispatchQueue.main.async { [parent] in
                // Unless another pin was selected instead
                if parent?.selection.wrappedValue == id, mapView.selectedAnnotations.isEmpty {
                    parent?.selection.wrappedValue = nil
                }
            }
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated _: Bool) {
            // A map that can't be moved only goes where it is told
            guard hasShownTarget, mapView.isUserInteractionEnabled, mapView.bounds.width > 0 else { return }
            let camera = MapCamera(mapView.camera)
            shownKey = Target.camera(camera).key
            let region = mapView.region
            let metersPerPoint = metersPerPoint(of: mapView)
            DispatchQueue.main.async { [parent] in
                parent?.position = .camera(camera)
                parent?.onCameraChange(region, metersPerPoint)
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
