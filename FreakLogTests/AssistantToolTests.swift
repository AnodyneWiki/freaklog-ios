import CoreData
import XCTest
@testable import FreakLog

@MainActor
final class AssistantToolTests: XCTestCase {
  func testToolsFindExperiencesBySubstanceAndOpenThem() async throws {
    let context = PersistenceController(inMemory: true).viewContext
    let experience = Experience.create(at: Date(timeIntervalSince1970: 1_795_287_600), title: "Saturday", in: context)
    experience.text = "Danced all night"
    let ingestion = Ingestion(context: context)
    ingestion.substanceName = "MDMA"
    ingestion.time = Date(timeIntervalSince1970: 1_795_287_600)
    ingestion.dose = 100
    ingestion.units = "mg"
    ingestion.administrationRoute = AdministrationRoute.oral.rawValue
    ingestion.experience = experience
    try context.save()
    let toolbox = AssistantToolbox(context: context, includesAnodyneWiki: false)

    let found = await toolbox.run(AssistantToolCall(
      id: nil,
      name: "find_experiences",
      arguments: ["substance": "mdm"]))
    let reference = try XCTUnwrap(found["experiences"]?.array?.first?["experience_id"]?.string)
    let details = await toolbox.run(AssistantToolCall(
      id: nil,
      name: "get_experience_details",
      arguments: ["experience_id": .string(reference), "max_notes_chars": "6"]))
    XCTAssertEqual(details["title"], "Saturday")
    XCTAssertEqual(details["notes"], "Danced")
    XCTAssertEqual(details["notes_truncated"], .bool(true))
    XCTAssertEqual(details["ingestions"]?.array?.first?["dose"], .number(100))
    let call = AssistantToolCall(id: nil, name: "get_experience_details", arguments: ["experience_id": .string(reference)])
    XCTAssertEqual(toolbox.progress(for: call), "Reading the session…")
  }

  func testFindExperiencesFiltersTheWholeJournalAndPages() async throws {
    let context = PersistenceController(inMemory: true).viewContext
    let start = Date(timeIntervalSince1970: 1_700_000_000)
    for day in 0 ..< 60 {
      let experience = Experience.create(
        at: start.addingTimeInterval(Double(day) * 24 * 60 * 60),
        title: "Day \(day)",
        in: context)
      experience.isFavorite = day.isMultiple(of: 20)
      experience.text = day == 3 ? "Saw the northern lights" : ""
    }
    try context.save()
    let toolbox = AssistantToolbox(context: context, includesAnodyneWiki: false)
    func find(_ arguments: [String: JSONValue]) async -> JSONValue {
      await toolbox.run(AssistantToolCall(id: nil, name: "find_experiences", arguments: arguments))
    }

    let favorites = await find(["favorites_only": .bool(true)])
    XCTAssertEqual(favorites["total_matches"], .number(3))
    XCTAssertEqual(favorites["experiences"]?.array?.map { $0["title"] }, ["Day 40", "Day 20", "Day 0"])
    XCTAssertEqual(favorites["next_offset"], .null)

    let firstPage = await find(["limit": .number(50)])
    XCTAssertEqual(firstPage["total_matches"], .number(60))
    XCTAssertEqual(firstPage["next_offset"], .number(50))
    let lastPage = await find(["limit": .number(50), "offset": .number(50)])
    XCTAssertEqual(lastPage["experiences"]?.array?.count, 10)
    XCTAssertEqual(lastPage["experiences"]?.array?.last?["title"], "Day 0")
    XCTAssertEqual(lastPage["next_offset"], .null)

    let oldest = await find(["oldest_first": "true", "limit": .number(1)])
    XCTAssertEqual(oldest["experiences"]?.array?.first?["title"], "Day 0")
    let words = await find(["text": "northern LIGHTS"])
    XCTAssertEqual(words["experiences"]?.array?.map { $0["title"] }, ["Day 3"])

    let formatter = DateFormatter()
    formatter.dateFormat = "yyyy-MM-dd"
    let from = formatter.string(from: start.addingTimeInterval(10 * 24 * 60 * 60))
    let to = formatter.string(from: start.addingTimeInterval(12 * 24 * 60 * 60))
    let range = await find(["from": .string(from), "to": .string(to)])
    XCTAssertEqual(range["experiences"]?.array?.map { $0["title"] }, ["Day 12", "Day 11", "Day 10"])
    let reversed = await find(["from": .string(to), "to": .string(from)])
    XCTAssertEqual(reversed["status"], "error")
    let invalid = await find(["from": "last week"])
    XCTAssertEqual(invalid["status"], "error")

    XCTAssertTrue(toolbox.journalOverview().contains("60 experiences (3 marked as favorites)"))
  }

  func testToolsRejectBrokenCalls() async {
    let toolbox = makeToolbox()
    let unknown = await toolbox.run(AssistantToolCall(id: nil, name: "drop_database", arguments: [:]))
    XCTAssertEqual(unknown["status"], "error")
    let broken = await toolbox.run(AssistantToolCall(id: nil, name: "get_tolerance", arguments: [:], hasInvalidArguments: true))
    XCTAssertEqual(broken["status"], "error")
  }

  func testInteractionsAreCheckedByTheAppsNames() async {
    let result = await makeToolbox().run(AssistantToolCall(
      id: nil,
      name: "check_interactions",
      arguments: ["substances": .array(["Molly", "ethanol"])]))
    XCTAssertEqual(result["substances"], .array(["MDMA", "Alcohol"]))
    XCTAssertEqual(result["interactions"]?.array?.first?["risk"]?.string?.isEmpty, false)
  }

  func testActiveIngestionsUseOnlyPersonalEntriesThatHaveStarted() async throws {
    let context = PersistenceController(inMemory: true).viewContext
    for (name, consumer, offset) in [("Personal", nil, -60.0), ("Other", "Guest", -60.0), ("Future", nil, 3600.0)] {
      let ingestion = Ingestion(context: context)
      ingestion.substanceName = name
      ingestion.consumerName = consumer
      ingestion.time = Date.now.addingTimeInterval(offset)
    }
    try context.save()
    let toolbox = AssistantToolbox(context: context, includesAnodyneWiki: false)
    let result = await toolbox.run(AssistantToolCall(id: nil, name: "get_active_ingestions", arguments: [:]))
    let entries = try XCTUnwrap(result["ingestions"]?.array)
    XCTAssertEqual(entries.count, 1)
    XCTAssertEqual(entries.first?["substance"], "Personal")
  }

  func testSchemasListRequiredParameters() {
    let schema = AssistantToolbox.schema(of: [
      .init(name: "substance", description: "", kind: .string, isRequired: true),
      .init(name: "names", description: "", kind: .stringArray),
    ])
    XCTAssertEqual(schema["required"], .array(["substance"]))
    XCTAssertEqual(schema["properties"]?["names"]?["items"]?["type"], "string")
  }

  func testWebSearchToolIsOptInAndIndependentOfModelProvider() {
    let context = PersistenceController(inMemory: true).viewContext
    let defaultTools = AssistantToolbox(context: context, includesAnodyneWiki: false)
    let enabledTools = AssistantToolbox(
      context: context, includesAnodyneWiki: false, includesWebAccess: true)
    XCTAssertFalse(defaultTools.specs.contains { $0.name == "search_web" })
    XCTAssertTrue(enabledTools.specs.contains { $0.name == "search_web" })
    XCTAssertFalse(defaultTools.specs.contains { $0.name == "lookup_wikipedia" })
    XCTAssertTrue(enabledTools.specs.contains { $0.name == "lookup_wikipedia" })
  }

  func testWikipediaUsesOneBoundedLookupWithSourceLinks() throws {
    let lookup = try AssistantWikipedia.requestURL(query: "Ada Lovelace", mode: .summary, language: "de", textLimit: 800)
    XCTAssertEqual(lookup.host, "de.wikipedia.org")
    XCTAssertEqual(lookup.path, "/w/api.php")
    let lookupParameters = URLComponents(url: lookup, resolvingAgainstBaseURL: false)?.queryItems ?? []
    XCTAssertTrue(lookupParameters.contains(.init(name: "titles", value: "Ada Lovelace")))
    XCTAssertTrue(lookupParameters.contains(.init(name: "exchars", value: "800")))
    XCTAssertTrue(lookupParameters.contains(.init(name: "redirects", value: "1")))
    XCTAssertThrowsError(try AssistantWikipedia.requestURL(query: "Earth|Moon", mode: .summary, language: "en", textLimit: 800))

    let search = try AssistantWikipedia.requestURL(query: "C++", mode: .search, language: "en", textLimit: 800)
    let searchParameters = URLComponents(url: search, resolvingAgainstBaseURL: false)?.queryItems ?? []
    XCTAssertTrue(searchParameters.contains(.init(name: "generator", value: "search")))
    XCTAssertTrue(searchParameters.contains(.init(name: "gsrlimit", value: "3")))
    XCTAssertTrue(searchParameters.contains(.init(name: "exchars", value: "240")))
    XCTAssertTrue(search.absoluteString.contains("C%2B%2B"))

    let reply: JSONValue = .object([
      "query": .object([
        "pages": .array([.object([
          "title": "Ada Lovelace",
          "extract": "English mathematician and writer.",
        ])]),
      ]),
    ])
    let summary = try AssistantWikipedia.result(from: reply, mode: .summary, language: "de", textLimit: 10)
    XCTAssertEqual(summary["summary"], "English ma…")
    XCTAssertEqual(summary["url"], "https://de.wikipedia.org/wiki/Ada_Lovelace")
    XCTAssertEqual(summary["page_type"], "standard")
    XCTAssertThrowsError(try AssistantWikipedia.result(from: .object([:]), mode: .search, language: "en", textLimit: 10))
  }

  func testWikipediaPreservesSearchRankAndHandlesMissingPages() throws {
    let data = try XCTUnwrap(JSONValue(jsonText: """
      {"query":{"pages":[
        {"index":2,"title":"Mercury (disambiguation)","pageprops":{"disambiguation":""}},
        {"index":1,"title":"Mercury (planet)","extract":"The first planet."},
        {"index":3,"title":"Missing","missing":true}
      ]}}
      """))
    let search = try AssistantWikipedia.result(from: data, mode: .search, language: "en", textLimit: 800)
    XCTAssertEqual(search["results"]?.array?.map { $0["title"] }, ["Mercury (planet)", "Mercury (disambiguation)"])
    XCTAssertEqual(search["results"]?.array?.last?["page_type"], "disambiguation")
    let empty = try AssistantWikipedia.result(
      from: .object(["batchcomplete": .bool(true)]), mode: .search, language: "en", textLimit: 800)
    XCTAssertEqual(empty["results"], .array([]))
  }

  func testWebSearchSendsOnlyTheQueryAndPreservesSourceLinks() throws {
    let request = AssistantWebSearch.requestBody(query: "SwiftUI toolbar")
    XCTAssertEqual(request["method"], "tools/call")
    XCTAssertEqual(request["params"]?["name"], "web_search_exa")
    XCTAssertEqual(request["params"]?["arguments"], .object(["query": "SwiftUI toolbar", "numResults": .number(3)]))

    let reply: JSONValue = .object([
      "result": .object([
        "content": .array([.object([
          "type": "text",
          "text": "Title: First\nURL: https://example.com/one\nHighlights:\nFirst excerpt.\n\n---\n\nTitle: Second\nURL: https://example.com/two\nHighlights:\nSecond excerpt.",
        ])]),
      ]),
    ])
    let result = try AssistantWebSearch.result(from: reply, textLimit: 800)
    let sources = try XCTUnwrap(result["results"]?.array?.compactMap(\.string))
    XCTAssertEqual(sources.count, 2)
    XCTAssertTrue(sources[0].contains("https://example.com/one"))
    XCTAssertTrue(sources[1].contains("https://example.com/two"))
    XCTAssertThrowsError(try AssistantWebSearch.result(
      from: .object(["error": .object(["message": "Rate limited"])]), textLimit: 800))
  }

  func testAnodyneUserNoteJSONIncludesAnnotationsAndOmitsEmptyFields() throws {
    let note = AnodyneUserNote(
      user: "emily",
      substanceName: "MDMA",
      routes: [.init(name: "Oral", dosage: "90 mg", onset: "30 min", comeup: "45 min", duration: "4 h")],
      effects: ["euphoria"],
      effectGroups: [.init(heading: "Oral 90 mg", effects: ["jaw clenching"])],
      afterEffects: ["mild fatigue"],
      tolerance: ["wait 3 months"],
      notes: ["Take with electrolytes."])
    let instance = try XCTUnwrap(URL(string: "https://wiki.example.org/alternate"))
    let json = AssistantToolbox.anodyneUserNoteJSON(note, instance: instance, textLimit: 200)
    XCTAssertEqual(json["url"], "https://wiki.example.org/alternate/user/emily")
    XCTAssertEqual(json["user"], "emily")
    XCTAssertEqual(json["substance"], "MDMA")
    XCTAssertEqual(json["routes"]?.array?.first?["dosage"], "90 mg")
    XCTAssertEqual(json["routes"]?.array?.first?["onset"], "30 min")
    XCTAssertEqual(json["effects"]?.array, ["euphoria"])
    XCTAssertEqual(json["effect_groups"]?.array?.first?["heading"], "Oral 90 mg")
    XCTAssertEqual(json["after_effects"]?.array, ["mild fatigue"])
    XCTAssertEqual(json["tolerance"]?.array, ["wait 3 months"])
    XCTAssertEqual(json["notes"]?.array, ["Take with electrolytes."])
    XCTAssertNil(json["odor"])
    XCTAssertNil(json["forms"])
  }

  func testArgumentsAreClamped() {
    let arguments: [String: JSONValue] = ["limit": "500", "days": .number(-3), "huge": .number(1e100)]
    XCTAssertEqual(arguments.integer("huge", default: 10, in: 1 ... 50), 50)
    XCTAssertEqual(arguments.integer("limit", default: 10, in: 1 ... 50), 50)
    XCTAssertEqual(arguments.integer("days", default: 30, in: 1 ... 730), 1)
    XCTAssertEqual(arguments.integer("missing", default: 30, in: 1 ... 730), 30)
  }

  private func makeToolbox() -> AssistantToolbox {
    AssistantToolbox(context: PersistenceController(inMemory: true).viewContext, includesAnodyneWiki: false)
  }
}
