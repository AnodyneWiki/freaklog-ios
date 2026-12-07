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

    func testOvernightJournalDayBoundaryGroupsEarlyMorningWithPreviousDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let midnight = calendar.startOfDay(for: start)
        let previous = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: midnight))
        let earlyMorning = midnight.addingTimeInterval(2 * 3_600)
        let boundary = midnight.addingTimeInterval(4 * 3_600)
        let journalDay = JournalDay(startHour: 4, calendar: calendar)
        XCTAssertEqual(journalDay.label(for: earlyMorning), previous)
        XCTAssertEqual(journalDay.label(for: boundary), midnight)
    }

    func testJournalDayBoundaryAdvancesAtFirstAvailableLocalTimeAcrossDST() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let iso = ISO8601DateFormatter()
        let beforeSpringBoundary = try XCTUnwrap(iso.date(from: "2026-03-08T06:59:59Z"))
        let springBoundary = try XCTUnwrap(iso.date(from: "2026-03-08T07:00:00Z"))
        let spring = JournalDay(startHour: 2, calendar: calendar)
        XCTAssertEqual(spring.interval(of: .day, containing: beforeSpringBoundary)?.end, springBoundary)
        XCTAssertEqual(spring.interval(of: .day, containing: springBoundary)?.start, springBoundary)

        let firstFallBoundary = try XCTUnwrap(iso.date(from: "2026-11-01T05:00:00Z"))
        let secondFallBoundary = try XCTUnwrap(iso.date(from: "2026-11-01T06:00:00Z"))
        let fall = JournalDay(startHour: 1, calendar: calendar)
        XCTAssertEqual(fall.interval(of: .day, containing: firstFallBoundary)?.start, firstFallBoundary)
        XCTAssertEqual(fall.interval(of: .day, containing: secondFallBoundary)?.start, firstFallBoundary)
        XCTAssertEqual(fall.interval(of: .day, containing: secondFallBoundary)?.duration, 25 * 3_600)
    }

    @MainActor
    func testOneExperiencePerDayGroupsByJournalDayBoundary() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let context = PersistenceController(inMemory: true).viewContext
        let midnight = calendar.startOfDay(for: start)
        let morning = midnight.addingTimeInterval(5 * 3_600)
        let lateNight = midnight.addingTimeInterval(26 * 3_600) // 02:00 next calendar day, still same journal day (starts 04:00)
        let nextDay = midnight.addingTimeInterval(28 * 3_600) // 04:00 next calendar day = new journal day

        let experience = Experience.create(at: morning, in: context)
        let ingestion = Ingestion(context: context)
        ingestion.time = morning
        ingestion.experience = experience

        // Same journal day (21 hours later): joins when One Experience per Day is ON, not when OFF.
        XCTAssertEqual(
            ExperienceLogic.closestExperience(
                from: [experience], to: lateNight, oneExperiencePerDay: true, dayStartHour: 4, calendar: calendar
            ),
            experience
        )
        XCTAssertNil(
            ExperienceLogic.closestExperience(
                from: [experience], to: lateNight, oneExperiencePerDay: false, dayStartHour: 4, calendar: calendar
            )
        )

        // Next journal day: starts a new experience when One Experience per Day is ON, even if last ingestion was 2 hours ago.
        let lateIngestion = Ingestion(context: context)
        lateIngestion.time = lateNight
        lateIngestion.experience = experience
        XCTAssertNil(
            ExperienceLogic.closestExperience(
                from: [experience], to: nextDay, oneExperiencePerDay: true, dayStartHour: 4, calendar: calendar
            )
        )
        XCTAssertEqual(
            ExperienceLogic.closestExperience(
                from: [experience], to: nextDay, oneExperiencePerDay: false, dayStartHour: 4, calendar: calendar
            ),
            experience
        )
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
