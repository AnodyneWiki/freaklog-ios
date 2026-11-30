import CoreData
import XCTest
@testable import FreakLog

final class UnifiedSearchTests: XCTestCase {
    func testSearchTermsCombineFieldsAndKeepQuotedPhrases() {
        XCTAssertEqual(
            SearchLogic.unifiedTerms(in: #" caffeine "next morning" Alex caffeine "#),
            ["caffeine", "next morning", "Alex"]
        )
        XCTAssertTrue(SearchLogic.matches(terms: ["coffee", "cafe"], fields: ["Coffee", "Café visit"]))
        XCTAssertFalse(SearchLogic.matches(terms: ["coffee", "cafe visit"], fields: ["Coffee", "Cafe", "Visit"]))
        XCTAssertTrue(SearchLogic.substanceName("1P-LSD", matches: "1PLSD"))
    }

    @MainActor
    func testCompoundJournalSearchWorksInSQLiteStore() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let modelURL = try XCTUnwrap(Bundle.main.url(forResource: "Main", withExtension: "momd"))
        let model = try XCTUnwrap(NSManagedObjectModel(contentsOf: modelURL))
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        _ = try coordinator.addPersistentStore(
            type: .sqlite, at: directory.appendingPathComponent("test.sqlite"), options: nil
        )
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        let favorite = Experience(context: context)
        favorite.title = "Morning"
        favorite.sortDate = .now
        favorite.isFavorite = true

        let caffeine = Ingestion(context: context)
        caffeine.experience = favorite
        caffeine.substanceName = "Caffeine"
        caffeine.consumerName = "Alex"
        caffeine.time = .now

        let tea = CustomSubstance(context: context)
        tea.name = "Personal tea"
        tea.explanation = "special blend"
        let teaIngestion = Ingestion(context: context)
        teaIngestion.experience = favorite
        teaIngestion.substanceName = "Personal tea"
        teaIngestion.time = .now

        let note = TimedNote(context: context)
        note.experience = favorite
        note.note = "Headache went away"

        let rating = ShulginRating(context: context)
        rating.experience = favorite
        rating.option = ShulginRatingOption.twoPlus.rawValue

        let other = Experience(context: context)
        other.title = "Headache"
        other.sortDate = .now
        let otherIngestion = Ingestion(context: context)
        otherIngestion.experience = other
        otherIngestion.substanceName = "Caffeine"
        otherIngestion.consumerName = "Alex"
        otherIngestion.time = .now
        try context.save()

        let query = UnifiedJournalQuery(
            terms: ["caffeine", "special blend", "headache", "++"], customSubstances: [tea], favoritesOnly: true
        )
        XCTAssertEqual(try context.fetch(query.experiencesRequest(limit: 10)), [favorite])
        XCTAssertTrue(try context.fetch(query.ingestionsRequest(limit: 10)).isEmpty)

        let ingestionQuery = UnifiedJournalQuery(terms: ["caffeine", "alex"], customSubstances: [], favoritesOnly: true)
        XCTAssertEqual(try context.fetch(ingestionQuery.ingestionsRequest(limit: 10)), [caffeine])

        // Regression test: an experience with many ingestions and timed notes must not trigger
        // a CoreData Cartesian join explosion across multiple search terms.
        let busy = Experience(context: context)
        busy.title = "Long festival"
        busy.sortDate = .now
        for index in 0..<25 {
            let entry = Ingestion(context: context)
            entry.experience = busy
            entry.substanceName = index == 24 ? "Ketamine" : "Caffeine"
            entry.time = .now
        }
        for index in 0..<10 {
            let entry = TimedNote(context: context)
            entry.experience = busy
            entry.note = "Note \(index)"
        }
        try context.save()
        let multiTerm = UnifiedJournalQuery(
            terms: ["ketamine", "note 9", "festival"], customSubstances: [], favoritesOnly: false
        )
        XCTAssertEqual(try context.fetch(multiTerm.experiencesRequest(limit: 10)), [busy])
    }
}
