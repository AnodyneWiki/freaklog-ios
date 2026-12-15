import CoreData
import XCTest
@testable import FreakLog

@MainActor
final class ExperienceLocationTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testExperienceLocationsMoveToIngestionsWithoutOne() throws {
        let persistence = PersistenceController(inMemory: true)
        let context = persistence.viewContext
        let experience = Experience.create(at: start, in: context)
        experience.legacyLocation = ExperienceLocation.make(from: Location(name: "Club", longitude: 13.4, latitude: 52.5), in: context)
        let unlocated = addIngestion(at: start, to: experience, in: context)
        let located = addIngestion(at: start.addingTimeInterval(3600), to: experience, in: context)
        located.setLocation(Location(name: "Home", longitude: nil, latitude: nil))
        let empty = Experience.create(at: start, in: context)
        empty.legacyLocation = ExperienceLocation.make(from: Location(name: "Park", longitude: nil, latitude: nil), in: context)
        try context.save()

        try persistence.moveExperienceLocationsToIngestions(context)
        try context.save()

        XCTAssertNil(experience.legacyLocation)
        XCTAssertEqual(unlocated.location?.name, "Club")
        XCTAssertEqual(unlocated.location?.latitudeUnwrapped, 52.5)
        XCTAssertEqual(unlocated.location?.longitudeUnwrapped, 13.4)
        XCTAssertEqual(located.location?.name, "Home")
        // Nothing to take it over yet
        XCTAssertEqual(empty.legacyLocation?.name, "Park")
        let locations = try context.fetch(ExperienceLocation.fetchRequest())
        XCTAssertEqual(Set(locations.compactMap(\.name)), ["Club", "Home", "Park"])
    }

    func testExportNamesTheLocationAllIngestionsShare() throws {
        let context = PersistenceController(inMemory: true).viewContext
        let home = Location(name: "Home", longitude: 13.4, latitude: 52.5)
        let shared = Experience.create(at: start, in: context)
        for offset in [0.0, 3600] {
            addIngestion(at: start.addingTimeInterval(offset), to: shared, in: context).setLocation(home)
        }
        XCTAssertEqual(ExperienceCodable.location(of: shared), LocationCodable(name: "Home", latitude: 52.5, longitude: 13.4))

        let mixed = Experience.create(at: start, in: context)
        addIngestion(at: start, to: mixed, in: context).setLocation(home)
        addIngestion(at: start.addingTimeInterval(3600), to: mixed, in: context)
        XCTAssertNil(ExperienceCodable.location(of: mixed))

        let empty = Experience.create(at: start, in: context)
        empty.legacyLocation = ExperienceLocation.make(from: Location(name: "Park", longitude: nil, latitude: nil), in: context)
        XCTAssertEqual(ExperienceCodable.location(of: empty)?.name, "Park")
    }

    func testImportedExperienceLocationGoesToItsIngestions() throws {
        let fixture = #"""
          {"experiences":[
            {"title":"Night","text":"","creationDate":1700000000000,"location":{"name":"Club","latitude":52.5,"longitude":13.4},
             "ingestions":[
               {"substanceName":"Caffeine","time":1700000000000,"administrationRoute":"ORAL","units":"mg","isDoseAnEstimate":false},
               {"substanceName":"Caffeine","time":1700003600000,"administrationRoute":"ORAL","units":"mg","isDoseAnEstimate":false,
                "location":{"name":"Home"}}
             ]},
            {"title":"Walk","text":"","creationDate":1700000000000,"location":{"name":"Park"}}
          ]}
          """#
        let context = PersistenceController(inMemory: true).viewContext
        try JournalFile.read(Data(fixture.utf8)).insert(into: context)

        let experiences = try context.fetch(Experience.fetchRequest())
        let night = try XCTUnwrap(experiences.first { $0.title == "Night" })
        XCTAssertNil(night.legacyLocation)
        XCTAssertEqual(night.ingestionsSorted.map { $0.location?.name }, ["Club", "Home"])
        let walk = try XCTUnwrap(experiences.first { $0.title == "Walk" })
        XCTAssertEqual(walk.legacyLocation?.name, "Park")
    }

    @discardableResult
    private func addIngestion(at time: Date, to experience: Experience, in context: NSManagedObjectContext) -> Ingestion {
        let ingestion = Ingestion(context: context)
        ingestion.time = time
        ingestion.substanceName = "Caffeine"
        ingestion.experience = experience
        return ingestion
    }
}
