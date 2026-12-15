import MapKit
import SwiftUI

// A heatmap drawn by MapKit as part of the map, the way map heatmap layers usually work: for each tile, every
// place adds a Gaussian of a fixed size on screen, the sum is divided by the hottest spot at that zoom so that tiles
// agree, and a color ramp turns it into color. MapKit stretches the drawn tiles while the map moves and draws them
// again for the new zoom, so the heat stays on the map and below its labels. SwiftUI's Map can't draw custom
// overlays, so this one is an MKMapView.
enum IngestionHeatmap {
    // A place in map points (MKMapPoint) with how much it counts
    struct Point: Sendable {
        let x: Double
        let y: Double
        let weight: Double
    }

    // The spread of the heat around a place, in points on screen, and how far out it is still drawn
    static let spread: Double = 13
    static let reach: Double = 3 * spread

    // Logarithmic, so the place with by far the most ingestions doesn't hide all others
    static func points(of places: [IngestionMapPlace]) -> [Point] {
        places.map { place in
            let point = MKMapPoint(place.coordinate)
            return Point(x: point.x, y: point.y, weight: log2(1 + Double(place.ingestions.count)))
        }
    }

    // The heat at the centers of a grid of samples `spacing` apart, starting half a sample in from the origin
    static func heat(
        of points: [Point],
        originX: Double,
        originY: Double,
        columns: Int,
        rows: Int,
        spacing: Double,
        sigma: Double
    ) -> [Double] {
        var values = [Double](repeating: 0, count: columns * rows)
        let reach = 3 * sigma
        let factor = -1 / (2 * sigma * sigma)
        var columnWeights: [Double] = []
        var rowWeights: [Double] = []
        for point in points {
            let firstColumn = max(0, Int(((point.x - reach - originX) / spacing - 0.5).rounded(.up)))
            let lastColumn = min(columns - 1, Int(((point.x + reach - originX) / spacing - 0.5).rounded(.down)))
            let firstRow = max(0, Int(((point.y - reach - originY) / spacing - 0.5).rounded(.up)))
            let lastRow = min(rows - 1, Int(((point.y + reach - originY) / spacing - 0.5).rounded(.down)))
            guard firstColumn <= lastColumn, firstRow <= lastRow else { continue }
            // The Gaussian separates into a factor per column and one per row
            columnWeights = (firstColumn ... lastColumn).map { column in
                let dx = originX + (Double(column) + 0.5) * spacing - point.x
                return exp(dx * dx * factor)
            }
            rowWeights = (firstRow ... lastRow).map { row in
                let dy = originY + (Double(row) + 0.5) * spacing - point.y
                return point.weight * exp(dy * dy * factor)
            }
            for (rowOffset, rowWeight) in rowWeights.enumerated() {
                let start = (firstRow + rowOffset) * columns + firstColumn
                for (columnOffset, columnWeight) in columnWeights.enumerated() {
                    values[start + columnOffset] += rowWeight * columnWeight
                }
            }
        }
        return values
    }

    // The hottest spot, which is at one of the places
    static func hottest(of points: [Point], sigma: Double) -> Double {
        let reach = 3 * sigma
        let factor = -1 / (2 * sigma * sigma)
        // Places in cells as large as the reach, so only neighboring cells need to be looked at
        var cells: [SIMD2<Int>: [Point]] = [:]
        func cell(_ point: Point) -> SIMD2<Int> {
            SIMD2(Int((point.x / reach).rounded(.down)), Int((point.y / reach).rounded(.down)))
        }
        for point in points {
            cells[cell(point), default: []].append(point)
        }
        var hottest: Double = 0
        for point in points {
            let center = cell(point)
            var sum: Double = 0
            for dx in -1 ... 1 {
                for dy in -1 ... 1 {
                    for other in cells[center &+ SIMD2(dx, dy)] ?? [] {
                        let x = other.x - point.x, y = other.y - point.y
                        sum += other.weight * exp((x * x + y * y) * factor)
                    }
                }
            }
            hottest = max(hottest, sum)
        }
        return hottest
    }

    // Premultiplied RGBA for each of 256 shares of the hottest spot: fading in from transparent, then from warm
    // yellow through orange to deep red. Fading in slowly hides where the heat of a place stops being drawn.
    static let colorRamp: [UInt32] = {
        let stops: [(at: Double, red: Double, green: Double, blue: Double, alpha: Double)] = [
            (0, 1, 0.82, 0.3, 0),
            (0.3, 1, 0.74, 0.22, 0.48),
            (0.55, 1, 0.52, 0.12, 0.64),
            (0.8, 0.97, 0.28, 0.1, 0.78),
            (1, 0.82, 0.06, 0.14, 0.88),
        ]
        return (0 ..< 256).map { index in
            let share = Double(index) / 255
            let upper = stops.firstIndex { $0.at >= share } ?? stops.count - 1
            let lower = max(upper - 1, 0)
            let a = stops[lower], b = stops[upper]
            let t = b.at > a.at ? (share - a.at) / (b.at - a.at) : 0
            func mix(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
            let alpha = mix(a.alpha, b.alpha)
            let red = UInt32((mix(a.red, b.red) * alpha * 255).rounded())
            let green = UInt32((mix(a.green, b.green) * alpha * 255).rounded())
            let blue = UInt32((mix(a.blue, b.blue) * alpha * 255).rounded())
            // Bytes in memory: red, green, blue, alpha
            return red | green << 8 | blue << 16 | UInt32((alpha * 255).rounded()) << 24
        }
    }()

    // The share of the hottest spot a heat value is shown as. The square root lifts places with few ingestions.
    static func share(of heat: Double, hottest: Double) -> Double {
        guard hottest > 0 else { return 0 }
        return min(heat / hottest, 1).squareRoot()
    }

    static func image(heat: [Double], columns: Int, rows: Int, hottest: Double) -> CGImage? {
        let ramp = colorRamp
        var pixels = heat.map { ramp[Int((share(of: $0, hottest: hottest) * 255).rounded())] }
        guard pixels.contains(where: { $0 != 0 }) else { return nil }
        return pixels.withUnsafeMutableBytes { bytes in
            CGContext(
                data: bytes.baseAddress,
                width: columns,
                height: rows,
                bitsPerComponent: 8,
                bytesPerRow: columns * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            )?.makeImage()
        }
    }
}

// Covers the whole world; what it shows comes from its renderer
fileprivate final class HeatmapOverlay: NSObject, MKOverlay {
    let coordinate = CLLocationCoordinate2D(latitude: 0, longitude: 0)
    let boundingMapRect = MKMapRect.world
}

// Draws tiles on background threads, so the points and the hottest spot per zoom are behind a lock
fileprivate final class HeatmapRenderer: MKOverlayRenderer, @unchecked Sendable {
    private let lock = NSLock()
    private var points: [IngestionHeatmap.Point] = []
    private var hottestByZoom: [MKZoomScale: Double] = [:]
    // Screen points per sample; the image is smoothed when it is drawn larger
    private let pointsPerSample: Double = 1.5

    func setPoints(_ points: [IngestionHeatmap.Point]) {
        lock.withLock {
            self.points = points
            hottestByZoom = [:]
        }
        setNeedsDisplay()
    }

    private func pointsAndHottest(zoomScale: MKZoomScale) -> ([IngestionHeatmap.Point], Double) {
        lock.withLock {
            let sigma = IngestionHeatmap.spread / zoomScale
            if hottestByZoom[zoomScale] == nil {
                hottestByZoom[zoomScale] = IngestionHeatmap.hottest(of: points, sigma: sigma)
            }
            return (points, hottestByZoom[zoomScale] ?? 0)
        }
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        let (points, hottest) = pointsAndHottest(zoomScale: zoomScale)
        let sigma = IngestionHeatmap.spread / zoomScale
        let reach = 3 * sigma
        let nearby = points.filter { point in
            point.x > mapRect.minX - reach && point.x < mapRect.maxX + reach
                && point.y > mapRect.minY - reach && point.y < mapRect.maxY + reach
        }
        guard !nearby.isEmpty else { return }
        let spacing = pointsPerSample / zoomScale
        let columns = max(1, Int((mapRect.width / spacing).rounded(.up)))
        let rows = max(1, Int((mapRect.height / spacing).rounded(.up)))
        let heat = IngestionHeatmap.heat(
            of: nearby,
            originX: mapRect.minX,
            originY: mapRect.minY,
            columns: columns,
            rows: rows,
            spacing: spacing,
            sigma: sigma
        )
        guard let image = IngestionHeatmap.image(heat: heat, columns: columns, rows: rows, hottest: hottest)
        else { return }
        let rect = rect(for: MKMapRect(x: mapRect.minX, y: mapRect.minY, width: Double(columns) * spacing, height: Double(rows) * spacing))
        // The image's first row is the tile's top, and map points grow downwards
        context.saveGState()
        context.interpolationQuality = .high
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }
}

// A muted map with the heatmap of places
struct HeatmapMapView: UIViewRepresentable {
    let places: [IngestionMapPlace]
    // Where to show: set it to move the map, and the map sets it to its camera after it was moved
    @Binding var position: MapCameraPosition
    // Where to start when the position is neither a region nor a camera
    var startCamera: MapCamera?
    var isInteractive = true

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
        mapView.addOverlay(context.coordinator.overlay, level: .aboveRoads)
        return mapView
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onCameraChange = { camera in
            position = .camera(camera)
        }
        let ids = places.map { "\($0.id) \($0.ingestions.count)" }
        if ids != coordinator.placeIDs {
            coordinator.placeIDs = ids
            coordinator.renderer.setPoints(IngestionHeatmap.points(of: places))
        }

        let target: Target? = if let camera = position.camera {
            .camera(camera)
        } else if let region = position.region {
            .region(region)
        } else if let startCamera {
            .camera(startCamera)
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

    final class Coordinator: NSObject, MKMapViewDelegate {
        fileprivate let overlay = HeatmapOverlay()
        fileprivate let renderer: HeatmapRenderer
        var placeIDs: [String]?
        var shownKey: String?
        var hasShownTarget = false
        var onCameraChange: (MapCamera) -> Void = { _ in }

        override init() {
            renderer = HeatmapRenderer(overlay: overlay)
        }

        func mapView(_: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            overlay === self.overlay ? renderer : MKOverlayRenderer(overlay: overlay)
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated _: Bool) {
            // A map that can't be moved only goes where it is told
            guard hasShownTarget, mapView.isUserInteractionEnabled else { return }
            let camera = MapCamera(mapView.camera)
            shownKey = Target.camera(camera).key
            DispatchQueue.main.async { [onCameraChange] in
                onCameraChange(camera)
            }
        }
    }
}

extension MKMapRect {
    init(_ region: MKCoordinateRegion) {
        let topLeft = MKMapPoint(CLLocationCoordinate2D(
            latitude: min(region.center.latitude + region.span.latitudeDelta / 2, 85),
            longitude: region.center.longitude - region.span.longitudeDelta / 2
        ))
        let bottomRight = MKMapPoint(CLLocationCoordinate2D(
            latitude: max(region.center.latitude - region.span.latitudeDelta / 2, -85),
            longitude: region.center.longitude + region.span.longitudeDelta / 2
        ))
        self.init(x: topLeft.x, y: topLeft.y, width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y)
    }
}
