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

    func testJournalMapShowsOnlyTheUsersOwnIngestions() throws {
        let context = PersistenceController(inMemory: true).viewContext
        let experience = Experience.create(at: start, in: context)
        let mine = addIngestion(at: start, to: experience, in: context)
        mine.setLocation(Location(name: "Home", longitude: 13.4, latitude: 52.5))
        let blankName = addIngestion(at: start.addingTimeInterval(60), to: experience, in: context)
        blankName.consumerName = "  "
        blankName.setLocation(Location(name: "Park", longitude: 13.1, latitude: 52.4))
        let friends = addIngestion(at: start.addingTimeInterval(120), to: experience, in: context)
        friends.consumerName = "Alex"
        friends.setLocation(Location(name: "Club", longitude: 13.44, latitude: 52.51))
        try context.save()

        let locations = try context.fetch(PersistenceController.personalIngestionLocationsRequest())
        XCTAssertEqual(Set(locations.compactMap(\.name)), ["Home", "Park"])
        let places = IngestionMapPlace.places(from: locations.compactMap(\.ingestion))
        XCTAssertEqual(places.map(\.name), ["Home", "Park"])
    }

    func testPinsMergeWhenTheyWouldCoverEachOtherAndSplitWhenZoomedIn() throws {
        let context = PersistenceController(inMemory: true).viewContext
        let experience = Experience.create(at: start, in: context)
        // A few meters apart, the second one twice, and one far away
        for (index, latitude) in [52.5, 52.5002, 52.5002, 52.51].enumerated() {
            addIngestion(at: start.addingTimeInterval(Double(index) * 60), to: experience, in: context)
                .setLocation(Location(name: "Spot \(latitude)", longitude: 13.4, latitude: latitude))
        }
        try context.save()

        let places = IngestionMapPlace.places(from: experience.ingestionsSorted)
        XCTAssertEqual(places.map(\.ingestions.count), [1, 2, 1])
        // Zoomed out, the two close pins are one, at the place with more ingestions
        let zoomedOut = IngestionMapPlace.pins(of: places, metersPerPoint: 10)
        XCTAssertEqual(zoomedOut.map(\.id), [places[1].id, places[2].id])
        XCTAssertEqual(zoomedOut.first?.ingestions.count, 3)
        XCTAssertEqual(zoomedOut.first?.name, "Spot 52.5002")
        // Zoomed far out, only places close to each other share a pin, not ones a kilometer apart
        XCTAssertEqual(IngestionMapPlace.pins(of: places, metersPerPoint: 2000).map(\.id), [places[1].id, places[2].id])
        XCTAssertEqual(IngestionMapPlace.count(of: places), 2)
        // Zoomed in, every place has its pin
        XCTAssertEqual(IngestionMapPlace.pins(of: places, metersPerPoint: 0.5).map(\.id), places.map(\.id))
        XCTAssertEqual(IngestionMapPlace.pins(of: places, metersPerPoint: nil).map(\.id), places.map(\.id))
    }

    // MARK: Naming where an experience took place

    private typealias Coordinate = LocationSummary.Coordinate
    private let kreuzberg = Coordinate(latitude: 52.4986, longitude: 13.4030)
    private let kreuzbergClub = Coordinate(latitude: 52.4970, longitude: 13.4210)
    private let mitte = Coordinate(latitude: 52.5200, longitude: 13.4050)
    private let potsdam = Coordinate(latitude: 52.3906, longitude: 13.0645)
    private let leipzig = Coordinate(latitude: 51.3397, longitude: 12.3731)
    private let amsterdam = Coordinate(latitude: 52.3676, longitude: 4.9041)

    private func location(_ name: String, _ coordinate: Coordinate? = nil) -> Location {
        Location(name: name, longitude: coordinate?.longitude, latitude: coordinate?.latitude)
    }

    private func area(_ subLocality: String?, _ locality: String?, _ region: String?, _ country: String) -> PlaceArea {
        PlaceArea(subLocality: subLocality, locality: locality, administrativeArea: region, country: country)
    }

    func testPlacesGroupNamesAndPutTheMostUsedFirst() {
        let places = LocationSummary.places(from: [
            location("Club", kreuzbergClub), location("Home", kreuzberg), location(" home ", kreuzberg), location("  "),
        ])
        XCTAssertEqual(places.map(\.name), ["Home", "Club"])
        XCTAssertEqual(places.map(\.count), [2, 1])
        XCTAssertEqual(places[0].coordinates, [kreuzberg])
    }

    func testOnePlaceOrOneSpotIsNamedItself() {
        let one = LocationSummary.places(from: [location("Home"), location("Home")])
        XCTAssertEqual(LocationSummary.name(for: one, areas: [:]), "Home")
        XCTAssertNil(LocationSummary.name(for: [], areas: [:]))

        // The same address picked under two names, about 20 meters apart
        let nearby = Coordinate(latitude: kreuzberg.latitude + 0.0002, longitude: kreuzberg.longitude)
        let spot = LocationSummary.places(from: [location("Flat", nearby), location("Home", kreuzberg), location("Home", kreuzberg)])
        XCTAssertTrue(LocationSummary.coordinatesNeedingAreas(for: spot).isEmpty)
        XCTAssertEqual(LocationSummary.name(for: spot, areas: [:]), "Home")
    }

    func testPlacesAreNamedByTheSmallestAreaTheyShare() {
        let places = LocationSummary.places(from: [location("Home", kreuzberg), location("Club", kreuzbergClub)])
        XCTAssertEqual(Set(LocationSummary.coordinatesNeedingAreas(for: places)), [kreuzberg, kreuzbergClub])
        let berlin = area(nil, "Berlin", "Berlin", "Germany")
        let sameNeighborhood = [
            kreuzberg: area("Kreuzberg", "Berlin", "Berlin", "Germany"),
            kreuzbergClub: area("Kreuzberg", "Berlin", "Berlin", "Germany"),
        ]
        XCTAssertEqual(LocationSummary.name(for: places, areas: sameNeighborhood), "Kreuzberg, Berlin")
        let sameCity = [kreuzberg: area("Kreuzberg", "Berlin", "Berlin", "Germany"), kreuzbergClub: berlin]
        XCTAssertEqual(LocationSummary.name(for: places, areas: sameCity), "Berlin")
        // Not looked up yet
        XCTAssertEqual(LocationSummary.name(for: places, areas: [kreuzberg: berlin]), "Home and Club")
    }

    func testTwoCitiesAreNamedRatherThanTheirCountry() {
        let twoCities = LocationSummary.places(from: [location("Home", mitte), location("Park", potsdam)])
        let areas = [
            mitte: area("Mitte", "Berlin", "Berlin", "Germany"),
            potsdam: area(nil, "Potsdam", "Brandenburg", "Germany"),
            leipzig: area(nil, "Leipzig", "Saxony", "Germany"),
            amsterdam: area(nil, "Amsterdam", "North Holland", "Netherlands"),
        ]
        XCTAssertEqual(LocationSummary.name(for: twoCities, areas: areas), "Berlin and Potsdam")
        let threeCities = LocationSummary.places(from: [location("Home", mitte), location("Park", potsdam), location("Club", leipzig)])
        XCTAssertEqual(LocationSummary.name(for: threeCities, areas: areas), "Germany")
        let threeCountries = LocationSummary.places(from: [
            location("Home", mitte), location("Home", mitte), location("Park", potsdam), location("Club", amsterdam),
        ])
        XCTAssertEqual(LocationSummary.name(for: threeCountries, areas: areas), "Home and 2 other places")
    }

    func testPlacesWithoutCoordinatesAreListed() {
        let places = LocationSummary.places(from: [location("Home", mitte), location("Festival")])
        XCTAssertTrue(LocationSummary.coordinatesNeedingAreas(for: places).isEmpty)
        XCTAssertEqual(LocationSummary.name(for: places, areas: [mitte: area("Mitte", "Berlin", "Berlin", "Germany")]), "Home and Festival")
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
