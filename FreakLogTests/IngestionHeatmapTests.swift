import XCTest
@testable import FreakLog

final class IngestionHeatmapTests: XCTestCase {
    private typealias Point = IngestionHeatmap.Point

    // The heat on a grid of 1×1 samples from (0, 0) to (100, 100)
    private func heat(of points: [Point], reach: Double = 12) -> [Double] {
        IngestionHeatmap.heat(of: points, originX: 0, originY: 0, columns: 100, rows: 100, spacing: 1, reach: reach)
    }

    func testHeatIsHighestAtAPlaceAndFadesToNothingAtItsReach() {
        let values = heat(of: [Point(x: 50.5, y: 50.5, weight: 2)])
        XCTAssertEqual(values[50 * 100 + 50], 2, accuracy: 1e-9)
        XCTAssertEqual(values.max(), values[50 * 100 + 50])
        // Symmetric, half its reach out
        XCTAssertEqual(values[50 * 100 + 56], 2 * pow(0.75, 4), accuracy: 1e-9)
        XCTAssertEqual(values[56 * 100 + 50], values[50 * 100 + 56], accuracy: 1e-9)
        // Round, not square: a corner of its square is past its reach
        XCTAssertEqual(values[59 * 100 + 59], 0)
        // Almost nothing just inside its reach, so its edge can't be seen, and nothing beyond
        XCTAssertLessThan(values[50 * 100 + 61], 0.002)
        XCTAssertEqual(values[50 * 100 + 62], 0)
        XCTAssertEqual(values[0], 0)
    }

    func testPlacesJustOutsideTheGridStillWarmItsEdge() {
        // So tiles drawn next to each other agree at their border
        let values = heat(of: [Point(x: -3, y: 50.5, weight: 1)])
        XCTAssertGreaterThan(values[50 * 100], 0)
        XCTAssertEqual(values[50 * 100 + 99], 0)
    }

    func testTheHottestSpotAddsUpNearbyPlaces() {
        let reach = 12.5
        let alone = IngestionHeatmap.hottest(of: [Point(x: 0, y: 0, weight: 1)], reach: reach)
        XCTAssertEqual(alone, 1, accuracy: 1e-9)
        let together = IngestionHeatmap.hottest(
            of: [Point(x: 0, y: 0, weight: 1), Point(x: 3, y: 4, weight: 1), Point(x: 500, y: 500, weight: 1)],
            reach: reach
        )
        XCTAssertEqual(together, 1 + pow(1 - 25 / (reach * reach), 4), accuracy: 1e-9)
        XCTAssertEqual(IngestionHeatmap.hottest(of: [], reach: reach), 0)
    }

    func testHeatKeepsItsSizeOnScreenZoomedOutAndGrowsOnScreenZoomedIn() {
        let metersPerMapPoint = 0.1
        // Zoomed out, a screen point covers 10 km
        let zoomedOut = 0.00001
        XCTAssertEqual(
            IngestionHeatmap.reach(zoomScale: zoomedOut, metersPerMapPoint: metersPerMapPoint) * zoomedOut,
            IngestionHeatmap.reach,
            accuracy: 1e-9
        )
        // Zoomed in, a screen point covers 5 cm: larger on screen, though smaller on the ground
        let zoomedIn = 2.0
        let reach = IngestionHeatmap.reach(zoomScale: zoomedIn, metersPerMapPoint: metersPerMapPoint)
        XCTAssertEqual(reach * zoomedIn, IngestionHeatmap.reach * 10, accuracy: 1e-9)
        XCTAssertLessThan(reach * metersPerMapPoint, IngestionHeatmap.reach * 10000)
    }

    func testNoHeatIsTransparentAndTheHottestIsOpaqueRed() {
        XCTAssertEqual(IngestionHeatmap.share(of: 0, hottest: 1), 0)
        XCTAssertEqual(IngestionHeatmap.share(of: 0.125, hottest: 1), 0.5, accuracy: 1e-9)
        XCTAssertEqual(IngestionHeatmap.share(of: 3, hottest: 1), 1)
        XCTAssertEqual(IngestionHeatmap.share(of: 1, hottest: 0), 0)
        let ramp = IngestionHeatmap.colorRamp
        XCTAssertEqual(ramp[0], 0)
        let hottest = ramp[255]
        XCTAssertGreaterThan(hottest >> 24, 200)
        XCTAssertGreaterThan(hottest & 0xFF, (hottest >> 8) & 0xFF)
    }

    func testAnImageOnlyWhereThereIsHeat() {
        XCTAssertNil(IngestionHeatmap.image(heat: [0, 0, 0, 0], columns: 2, rows: 2, hottest: 1))
        let image = IngestionHeatmap.image(heat: [0, 0.5, 1, 0], columns: 2, rows: 2, hottest: 1)
        XCTAssertEqual(image?.width, 2)
        XCTAssertEqual(image?.height, 2)
    }
}
