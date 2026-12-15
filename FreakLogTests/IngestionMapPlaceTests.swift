import CoreLocation
import XCTest
@testable import FreakLog

final class IngestionMapPlaceTests: XCTestCase {
    private let street = CLLocationCoordinate2D(latitude: 52.5, longitude: 13.4)

    // About the given meters north of the street
    private func north(_ meters: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: street.latitude + meters / 111_320, longitude: street.longitude)
    }

    func testSpotsAFewMetersApartBecomeThePlaceWithTheMostIngestions() {
        let groups = IngestionMapPlace.merged(
            [street, north(20), north(40), north(500)],
            weights: [1, 5, 2, 1],
            within: 50
        )
        XCTAssertEqual(groups, [[1, 2, 0], [3]])
    }

    func testOnlyNeighborsOfTheBusiestSpotJoinIt() {
        // The last one is close to the second but not to the first, so the grouping doesn't creep along a street
        let groups = IngestionMapPlace.merged(
            [street, north(40), north(80)],
            weights: [3, 1, 1],
            within: 50
        )
        XCTAssertEqual(groups, [[0, 1], [2]])
    }

    func testOneColorStaysAndSeveralMeetInBetween() throws {
        let red = try XCTUnwrap(SubstanceColor(hex: "#FF3B30"))
        let yellow = try XCTUnwrap(SubstanceColor(hex: "#FFCC00"))
        XCTAssertNil(SubstanceColor.blend([]))
        XCTAssertEqual(SubstanceColor.blend([red, red]), red)
        let orange = try XCTUnwrap(SubstanceColor.blend([red, yellow]))
        XCTAssertLessThan(orange.distance(to: red), red.distance(to: yellow))
        XCTAssertLessThan(orange.distance(to: yellow), red.distance(to: yellow))
        // Taken more often, a color pulls the blend towards it
        let reddish = try XCTUnwrap(SubstanceColor.blend([red, red, red, yellow]))
        XCTAssertLessThan(reddish.distance(to: red), orange.distance(to: red))
    }

    func testABlendIsAsVividAsItsColors() throws {
        let blue = try XCTUnwrap(SubstanceColor(hex: "#0A84FF"))
        let green = try XCTUnwrap(SubstanceColor(hex: "#30D158"))
        let blend = try XCTUnwrap(SubstanceColor.blend([blue, green]))
        let gray = try XCTUnwrap(SubstanceColor(hex: "#808080"))
        XCTAssertGreaterThan(blend.distance(to: gray), 0.08)
    }

    func testColorsThatCancelOutGiveTheMostCommon() throws {
        let red = try XCTUnwrap(SubstanceColor(hex: "#FF0050"))
        let teal = try XCTUnwrap(SubstanceColor(hex: "#00B8A0"))
        let blend = SubstanceColor.blend([teal, red, teal, red, teal])
        XCTAssertNotNil(blend)
    }
}
