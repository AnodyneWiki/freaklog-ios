import Foundation
import XCTest
@testable import FreakLog

final class TimelineModelTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testMergePreservesRouteTimingsAndUsesOneReferenceScale() {
        let oral = route(.oral)
        let inhaled = route(.inhaled, phaseSeconds: 75)
        let unmerged = model([oral, inhaled])
        let merged = model([oral, inhaled], merges: true)
        XCTAssertTrue(unmerged.supportsCombiningRoutes)
        XCTAssertEqual(unmerged.groupDrawables.count, 2)
        XCTAssertEqual(merged.groupDrawables.count, 1)
        XCTAssertEqual(merged.totalWidth, unmerged.totalWidth)
        XCTAssertEqual(merged.groupDrawables.first?.nonNormalizedHeight, 2)
        XCTAssertNotEqual(unmerged, merged)

        var incompatible = inhaled
        incompatible.commonDose = 30
        let withDifferentReference = model([oral, incompatible], merges: true)
        XCTAssertFalse(withDifferentReference.supportsCombiningRoutes)
        XCTAssertEqual(withDifferentReference.groupDrawables.count, 2)
    }

    func testUnknownUnitsPreventMerging() {
        let unknown = route(.oral, units: "mL")
        let known = route(.inhaled, delay: 300)
        let timeline = model([unknown, known], merges: true)
        XCTAssertFalse(timeline.supportsCombiningRoutes)
        XCTAssertEqual(timeline.groupDrawables.count, 2)
    }

    func testOlderLiveActivityPayloadDecodesWithoutNewPreferencesOrUnits() throws {
        let state = TimelineWidgetAttributes.ContentState(
            substanceGroups: [SubstanceIngestionGroup(substanceName: "Example", color: .blue, routeMinInfos: [route(.oral)])],
            everythingForEachRating: [], everythingForEachTimedNote: [],
            areRedosesDrawnIndividually: true, areSubstanceHeightsIndependent: true
        )
        let encoded = try JSONEncoder().encode(state)
        var payload = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var substances = try XCTUnwrap(payload["substanceGroups"] as? [[String: Any]])
        var routes = try XCTUnwrap(substances[0]["routeMinInfos"] as? [[String: Any]])
        var ingestions = try XCTUnwrap(routes[0]["ingestions"] as? [[String: Any]])
        ingestions[0].removeValue(forKey: "doseUnits")
        routes[0]["ingestions"] = ingestions
        routes[0].removeValue(forKey: "commonDoseUnits")
        substances[0]["routeMinInfos"] = routes
        payload["substanceGroups"] = substances
        let oldPayload = try JSONSerialization.data(withJSONObject: payload)
        let decoded = try JSONDecoder().decode(TimelineWidgetAttributes.ContentState.self, from: oldPayload)
        XCTAssertNil(decoded.combinesComparableRoutes)
        XCTAssertEqual(decoded.timelineModel.groupDrawables.count, 1)
    }

    private func route(_ route: AdministrationRoute, delay: TimeInterval = 0, phaseSeconds: Double = 60, units: String = "mg") -> RouteMinInfo {
        let phase = DurationRange(min: phaseSeconds, max: phaseSeconds, units: .seconds)
        return RouteMinInfo(
            route: route,
            ingestions: [IngestionMinInfo(dose: 10, time: start.addingTimeInterval(delay), endTime: nil, onsetDelayInHours: 0, doseUnits: units)],
            roaDuration: RoaDuration(onset: phase, comeup: phase, peak: phase, offset: phase, total: nil, afterglow: nil),
            commonDose: 10,
            commonDoseUnits: "mg"
        )
    }

    private func model(_ routes: [RouteMinInfo], merges: Bool = false) -> TimelineModel {
        TimelineModel(
            substanceGroups: [SubstanceIngestionGroup(substanceName: "Example", color: .blue, routeMinInfos: routes)],
            everythingForEachRating: [], everythingForEachTimedNote: [],
            areRedosesDrawnIndividually: true, areSubstanceHeightsIndependent: false,
            combinesComparableRoutes: merges
        )
    }
}
