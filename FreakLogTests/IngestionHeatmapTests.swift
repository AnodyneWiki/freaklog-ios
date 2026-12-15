import XCTest
@testable import FreakLog

final class IngestionHeatmapTests: XCTestCase {
    private typealias Point = IngestionHeatmap.Point

    // The heat on a grid of 1×1 samples from (0, 0) to (100, 100)
    private func heat(of points: [Point], sigma: Double = 5) -> [Double] {
        IngestionHeatmap.heat(of: points, originX: 0, originY: 0, columns: 100, rows: 100, spacing: 1, sigma: sigma)
    }

    func testHeatIsHighestAtAPlaceAndFadesWithinItsReach() {
        let values = heat(of: [Point(x: 50.5, y: 50.5, weight: 2)])
        XCTAssertEqual(values[50 * 100 + 50], 2, accuracy: 1e-9)
        XCTAssertEqual(values.max(), values[50 * 100 + 50])
        // Symmetric, one sigma out
        XCTAssertEqual(values[50 * 100 + 55], 2 * exp(-0.5), accuracy: 1e-9)
        XCTAssertEqual(values[55 * 100 + 50], values[50 * 100 + 55], accuracy: 1e-9)
        // Nothing beyond three sigma
        XCTAssertEqual(values[50 * 100 + 70], 0)
        XCTAssertEqual(values[0], 0)
    }

    func testPlacesJustOutsideTheGridStillWarmItsEdge() {
        // So tiles drawn next to each other agree at their border
        let values = heat(of: [Point(x: -3, y: 50.5, weight: 1)])
        XCTAssertGreaterThan(values[50 * 100], 0)
        XCTAssertEqual(values[50 * 100 + 99], 0)
    }

    func testTheHottestSpotAddsUpNearbyPlaces() {
        let sigma = 5.0
        let alone = IngestionHeatmap.hottest(of: [Point(x: 0, y: 0, weight: 1)], sigma: sigma)
        XCTAssertEqual(alone, 1, accuracy: 1e-9)
        let together = IngestionHeatmap.hottest(
            of: [Point(x: 0, y: 0, weight: 1), Point(x: 3, y: 4, weight: 1), Point(x: 500, y: 500, weight: 1)],
            sigma: sigma
        )
        XCTAssertEqual(together, 1 + exp(-25 / 50), accuracy: 1e-9)
        XCTAssertEqual(IngestionHeatmap.hottest(of: [], sigma: sigma), 0)
    }

    func testNoHeatIsTransparentAndTheHottestIsOpaqueRed() {
        XCTAssertEqual(IngestionHeatmap.share(of: 0, hottest: 1), 0)
        XCTAssertEqual(IngestionHeatmap.share(of: 0.25, hottest: 1), 0.5, accuracy: 1e-9)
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
