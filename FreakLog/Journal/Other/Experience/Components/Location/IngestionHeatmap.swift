import MapKit
import SwiftUI

// A heatmap drawn by MapKit as part of the map, the way map heatmap layers usually work: for each tile, every
// place adds a smooth bump, the sum is divided by the hottest spot at that zoom so that tiles agree, and a color ramp
// turns it into color. MapKit stretches the drawn tiles while the map moves and draws them again for the new zoom, so
// the heat stays on the map and below its labels. SwiftUI's Map can't draw custom overlays, so this one is an
// MKMapView.
enum IngestionHeatmap {
    // A place in map points (MKMapPoint) with how much it counts
    struct Point: Sendable {
        let x: Double
        let y: Double
        let weight: Double
    }

    // How far the heat of a place reaches on screen when zoomed out. Zoomed in past a screen point covering
    // `growthStart` meters, it grows a little with every step, so the heat doesn't shrink to dots between the streets
    // and nearby places still run together.
    static let reach: Double = 36
    static let growthStart: CLLocationDistance = 500
    static let growth = 0.25

    // The reach in map points at a zoom (screen points per map point)
    static func reach(zoomScale: Double, metersPerMapPoint: Double) -> Double {
        let metersPerPoint = metersPerMapPoint / zoomScale
        return reach * pow(max(1, growthStart / metersPerPoint), growth) / zoomScale
    }

    // Logarithmic, so the place with by far the most ingestions doesn't hide all others
    static func points(of places: [IngestionMapPlace]) -> [Point] {
        places.map { place in
            let point = MKMapPoint(place.coordinate)
            return Point(x: point.x, y: point.y, weight: log2(1 + Double(place.ingestions.count)))
        }
    }

    // The meters a map point covers where the places are, so their heat has the same size on the ground everywhere
    static func metersPerMapPoint(around places: [IngestionMapPlace]) -> Double {
        let latitudes = places.map(\.coordinate.latitude).sorted()
        return MKMetersPerMapPointAtLatitude(latitudes.isEmpty ? 0 : latitudes[latitudes.count / 2])
    }

    // The heat of a place at a squared distance: a bell like a Gaussian that flattens out to zero at the edge of its
    // reach, so its end can't be seen even with faint heat lifted by the cube root in `share`
    @inline(__always)
    static func kernel(squaredDistance: Double, squaredReach: Double) -> Double {
        let rest = 1 - squaredDistance / squaredReach
        guard rest > 0 else { return 0 }
        let squared = rest * rest
        return squared * squared
    }

    // The heat at the centers of a grid of samples `spacing` apart, starting half a sample in from the origin
    static func heat(
        of points: [Point],
        originX: Double,
        originY: Double,
        columns: Int,
        rows: Int,
        spacing: Double,
        reach: Double
    ) -> [Double] {
        var values = [Double](repeating: 0, count: columns * rows)
        let squaredReach = reach * reach
        values.withUnsafeMutableBufferPointer { values in
            var squaredColumnDistances = [Double](repeating: 0, count: columns)
            for point in points {
                let firstColumn = max(0, Int(((point.x - reach - originX) / spacing - 0.5).rounded(.up)))
                let lastColumn = min(columns - 1, Int(((point.x + reach - originX) / spacing - 0.5).rounded(.down)))
                let firstRow = max(0, Int(((point.y - reach - originY) / spacing - 0.5).rounded(.up)))
                let lastRow = min(rows - 1, Int(((point.y + reach - originY) / spacing - 0.5).rounded(.down)))
                guard firstColumn <= lastColumn, firstRow <= lastRow else { continue }
                for column in firstColumn ... lastColumn {
                    let dx = originX + (Double(column) + 0.5) * spacing - point.x
                    squaredColumnDistances[column] = dx * dx
                }
                for row in firstRow ... lastRow {
                    let dy = originY + (Double(row) + 0.5) * spacing - point.y
                    let squaredRowDistance = dy * dy
                    let start = row * columns
                    for column in firstColumn ... lastColumn {
                        values[start + column] += point.weight * kernel(
                            squaredDistance: squaredColumnDistances[column] + squaredRowDistance,
                            squaredReach: squaredReach
                        )
                    }
                }
            }
        }
        return values
    }

    // The hottest spot, which is at one of the places
    static func hottest(of points: [Point], reach: Double) -> Double {
        let squaredReach = reach * reach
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
                        sum += other.weight * kernel(squaredDistance: x * x + y * y, squaredReach: squaredReach)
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

    // The share of the hottest spot a heat value is shown as. The cube root lifts places with few ingestions, which
    // matters most zoomed in, where they no longer run together with the busy ones.
    static func share(of heat: Double, hottest: Double) -> Double {
        guard hottest > 0 else { return 0 }
        return cbrt(min(heat / hottest, 1))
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
    private var metersPerMapPoint: Double = 1
    private var hottestByZoom: [MKZoomScale: Double] = [:]
    // Screen points per sample at least, and samples per reach at least; the image is smoothed when it is drawn larger
    private let pointsPerSample: Double = 1.5
    private let samplesPerReach: Double = 24

    func setPoints(_ points: [IngestionHeatmap.Point], metersPerMapPoint: Double) {
        lock.withLock {
            self.points = points
            self.metersPerMapPoint = metersPerMapPoint
            hottestByZoom = [:]
        }
        setNeedsDisplay()
    }

    private func state(zoomScale: MKZoomScale) -> (points: [IngestionHeatmap.Point], reach: Double, hottest: Double) {
        lock.withLock {
            let reach = IngestionHeatmap.reach(zoomScale: zoomScale, metersPerMapPoint: metersPerMapPoint)
            if hottestByZoom[zoomScale] == nil {
                hottestByZoom[zoomScale] = IngestionHeatmap.hottest(of: points, reach: reach)
            }
            return (points, reach, hottestByZoom[zoomScale] ?? 0)
        }
    }

    override func draw(_ mapRect: MKMapRect, zoomScale: MKZoomScale, in context: CGContext) {
        let (points, reach, hottest) = state(zoomScale: zoomScale)
        let nearby = points.filter { point in
            point.x > mapRect.minX - reach && point.x < mapRect.maxX + reach
                && point.y > mapRect.minY - reach && point.y < mapRect.maxY + reach
        }
        guard !nearby.isEmpty else { return }
        // A wide reach is smooth, so it needs fewer samples
        let spacing = max(pointsPerSample / zoomScale, reach / samplesPerReach)
        // A sample more on every side, cut off when drawn, so the smoothing of the stretched image doesn't show
        // where tiles meet
        let columns = Int((mapRect.width / spacing).rounded(.up)) + 2
        let rows = Int((mapRect.height / spacing).rounded(.up)) + 2
        let origin = MKMapPoint(x: mapRect.minX - spacing, y: mapRect.minY - spacing)
        let heat = IngestionHeatmap.heat(
            of: nearby,
            originX: origin.x,
            originY: origin.y,
            columns: columns,
            rows: rows,
            spacing: spacing,
            reach: reach
        )
        guard let image = IngestionHeatmap.image(heat: heat, columns: columns, rows: rows, hottest: hottest)
        else { return }
        let rect = rect(for: MKMapRect(origin: origin, size: MKMapSize(width: Double(columns) * spacing, height: Double(rows) * spacing)))
        // The image's first row is the tile's top, and map points grow downwards
        context.saveGState()
        context.clip(to: self.rect(for: mapRect))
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
            coordinator.renderer.setPoints(
                IngestionHeatmap.points(of: places),
                metersPerMapPoint: IngestionHeatmap.metersPerMapPoint(around: places)
            )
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
