import CoreData
import Foundation

// Tools that look things up in the journal
extension AssistantToolbox {
  func journalTools() -> [Tool] {
    let progress = "Looking through your journal…"
    let dateParameters = [
      Parameter(name: "from", description: "Only from this day on, as YYYY-MM-DD.", kind: .string),
      Parameter(name: "to", description: "Only up to and including this day, as YYYY-MM-DD.", kind: .string),
    ]
    let pageParameters = [
      Parameter(
        name: "limit",
        description: "How many to return (default \(limits.defaultListLength), at most \(limits.maxListLength)).",
        kind: .integer),
      Parameter(
        name: "offset",
        description: "How many to skip, to get the next page: next_offset of the last result.",
        kind: .integer),
    ]
    return [
      Tool(
        name: "find_experiences",
        description: "Find experiences (sessions) in the whole journal, newest first, with optional filters that all have to match. Without filters it lists the latest sessions. Returns total_matches and pages of results; next_offset is set when there are more. Each result has the reference, title, date, favorite flag and substances.",
        parameters: [
          Parameter(
            name: "text",
            description: "Words to look for anywhere in the session: title, notes, timed notes, ingestion notes, substances, people, places. Every word has to match; quote phrases.",
            kind: .string),
          Parameter(
            name: "substance",
            description: "Only sessions in which this substance was logged; parts of names match too.",
            kind: .string),
          Parameter(name: "favorites_only", description: "Only sessions the user marked as favorites.", kind: .boolean),
        ] + dateParameters + [
          Parameter(name: "oldest_first", description: "Start with the oldest session instead of the newest.", kind: .boolean),
        ] + pageParameters,
        progress: progress,
        run: { [unowned self] arguments in
          let text = arguments.string("text")
          let range = try dayRange(arguments)
          let request = try PersistenceController.experiencesRequest(
            matching: text,
            substance: arguments.string("substance"),
            favoritesOnly: arguments.bool("favorites_only"),
            from: range.from,
            before: range.before,
            oldestFirst: arguments.bool("oldest_first"),
            customSubstances: context.fetch(PersistenceController.customSubstancesRequest()))
          return try page(of: request, arguments: arguments, key: "experiences") { experience in
            var overview = experienceOverview(experience).object ?? [:]
            if !text.isEmpty {
              overview["notes_excerpt"] = AssistantFormat.optionalText(experience.text, limit: 240)
            }
            return .object(overview)
          }
        }),
      Tool(
        name: "get_experience_details",
        description: "Read one experience: its notes, every ingestion, timed notes and Shulgin ratings. Call it with a reference from another tool when you need more than an overview. The notes are cut at max_notes_chars; notes_truncated says whether there is more.",
        parameters: [
          Parameter(
            name: "experience_id",
            description: "The experience's reference, e.g. 'e3'.",
            kind: .string,
            isRequired: true),
          Parameter(
            name: "max_notes_chars",
            description: "How many characters of the notes to include (default \(limits.defaultNotesCharacters), at most \(limits.maxNotesCharacters)).",
            kind: .integer),
        ],
        progress: "Reading the session…",
        run: { [unowned self] arguments in
          guard let experience = experience(for: arguments.string("experience_id")) else {
            return Self
              .error("There is no experience '\(arguments.string("experience_id"))'. Use a reference another tool returned.")
          }
          let notesLimit = arguments.integer(
            "max_notes_chars",
            default: limits.defaultNotesCharacters,
            in: 0 ... limits.maxNotesCharacters)
          return experienceDetails(experience, notesLimit: notesLimit)
        }),
      Tool(
        name: "find_ingestions",
        description: "List single ingestions across all experiences, newest first, optionally of one substance and within dates. Returns total_matches and pages of results; next_offset is set when there are more. Use it for doses and times, e.g. 'how much ketamine did I take in March?'.",
        parameters: [
          Parameter(
            name: "substance",
            description: "Only ingestions of this substance; parts of names match too.",
            kind: .string),
        ] + dateParameters + pageParameters,
        progress: progress,
        run: { [unowned self] arguments in
          let range = try dayRange(arguments)
          let request = PersistenceController.ingestionsRequest(
            from: range.from,
            before: range.before,
            substanceMatching: arguments.string("substance"),
            limit: 0)
          return try page(of: request, arguments: arguments, key: "ingestions") { ingestionJSON($0, includingExperience: true) }
        }),
      Tool(
        name: "get_substance_usage_stats",
        description: "Count the user's own ingestions per substance, most used first, with the first and last time and the days used; the whole journal unless limited to dates. Use it for patterns, like 'what have I used most this year?'.",
        parameters: dateParameters,
        progress: progress,
        run: { [unowned self] arguments in
          let range = try dayRange(arguments)
          // Every ingestion of the range is needed for counting; the cap only guards against runaway journals
          let request = PersistenceController.ingestionsRequest(
            from: range.from,
            before: range.before,
            personalOnly: true,
            limit: 20001)
          let fetched = try context.fetch(request)
          let ingestions = fetched.prefix(20000)
          let groups = Dictionary(grouping: ingestions, by: \.substanceNameUnwrapped)
            .sorted { $0.value.count == $1.value.count ? $0.key < $1.key : $0.value.count > $1.value.count }
          let listed = groups.prefix(limits.maxListLength)
          return Self.success([
            "total_ingestions": .number(Double(ingestions.count)),
            "older_ingestions_omitted": .bool(fetched.count > ingestions.count),
            "substances_not_listed": .number(Double(groups.count - listed.count)),
            "substances": .array(listed.map { name, ingestions in
              let times = ingestions.map(\.timeUnwrapped)
              let days = Set(times.map { Calendar.current.startOfDay(for: $0) })
              return .object([
                "substance": .string(PersistenceController.shared.displayName(for: name)),
                "times_logged": .number(Double(ingestions.count)),
                "days_used": .number(Double(days.count)),
                "first_time": times.min().map { .string(AssistantFormat.date($0)) } ?? .null,
                "last_time": times.max().map { .string(AssistantFormat.date($0)) } ?? .null,
              ])
            }),
          ])
        }),
    ]
  }

  // How big the journal is, for the instructions, so the model knows how far back its searches can go
  func journalOverview() -> String {
    let newest = PersistenceController.experiencesRequest(customSubstances: [])
    newest.fetchLimit = 1
    let oldest = PersistenceController.experiencesRequest(oldestFirst: true, customSubstances: [])
    oldest.fetchLimit = 1
    let favorites = PersistenceController.experiencesRequest(favoritesOnly: true, customSubstances: [])
    guard
      let count = try? context.count(for: PersistenceController.experiencesRequest()),
      let last = (try? context.fetch(newest))?.first,
      let first = (try? context.fetch(oldest))?.first
    else {
      return "The journal has no experiences yet."
    }
    let favoriteCount = (try? context.count(for: favorites)) ?? 0
    return "The journal has \(count) experiences (\(favoriteCount) marked as favorites), from "
      + "\(AssistantFormat.date(first.sortDateUnwrapped)) to \(AssistantFormat.date(last.sortDateUnwrapped))."
  }

  func experienceOverview(_ experience: Experience) -> JSONValue {
    let names = experience.ingestionsSorted.map(\.substanceNameUnwrapped).uniqued()
    return .object([
      "experience_id": .string(reference(for: experience)),
      "title": .string(experience.titleUnwrapped),
      "date": .string(AssistantFormat.date(experience.sortDateUnwrapped)),
      "is_favorite": .bool(experience.isFavorite),
      "ingestion_count": .number(Double(experience.ingestionsSorted.count)),
      "substances": AssistantFormat.strings(names.map(PersistenceController.shared.displayName)),
    ])
  }

  func experienceDetails(_ experience: Experience, notesLimit: Int) -> JSONValue {
    let notes = experience.textUnwrapped
    var details = experienceOverview(experience).object ?? [:]
    details["notes"] = .string(String(notes.prefix(notesLimit)))
    details["notes_truncated"] = .bool(notes.count > notesLimit)
    details["notes_total_chars"] = .number(Double(notes.count))
    let places = experience.locationPlaces
    let areas = PlaceAreas.shared.cachedAreas(for: LocationSummary.coordinatesNeedingAreas(for: places))
    details["location"] = LocationSummary.name(for: places, areas: areas).map { .string($0) } ?? .null
    details["ingestions"] = .array(experience.ingestionsSorted.prefix(limits.maxIngestions).map { ingestionJSON(
      $0,
      includingExperience: false) })
    details["timed_notes"] = .array(experience.timedNotesSorted.prefix(limits.maxIngestions).map { note in
      .object([
        "time": .string(AssistantFormat.date(note.timeUnwrapped)),
        "note": AssistantFormat.text(note.noteUnwrapped, limit: limits.maxTextCharacters),
      ])
    })
    details["ratings"] = .array(experience.ratingsUnwrapped.sorted { ($0.time ?? .distantPast) < ($1.time ?? .distantPast) }
      .map { rating in
        .object([
          "time": rating.time.map { .string(AssistantFormat.date($0)) } ?? "overall",
          "rating": .string(rating.optionUnwrapped.stringRepresentation),
        ])
      })
    return AssistantToolbox.success(details)
  }

  func ingestionJSON(_ ingestion: Ingestion, includingExperience: Bool) -> JSONValue {
    var json: [String: JSONValue] = [
      "time": .string(AssistantFormat.date(ingestion.timeUnwrapped)),
      "substance": .string(PersistenceController.shared.displayName(for: ingestion.substanceNameUnwrapped)),
      "dose": AssistantFormat.number(ingestion.pureSubstanceDose),
      "units": .string(ingestion.pureUnits),
      "route": .string(ingestion.administrationRouteUnwrapped.rawValue),
    ]
    if ingestion.isEstimate {
      json["is_estimate"] = .bool(true)
      if let deviation = ingestion.pureSubstanceEstimatedDoseStandardDeviation {
        json["estimate_deviation"] = AssistantFormat.number(deviation)
      }
    }
    if let customUnit = ingestion.customUnit, let dose = ingestion.doseUnwrapped {
      json["custom_unit_dose"] = .string("\(dose.formatted()) \(customUnit.unitUnwrapped) (\(customUnit.nameUnwrapped))")
    }
    if let formulation = ingestion.formulation {
      json["formulation"] = .string(formulation.nameUnwrapped)
    }
    if let endTime = ingestion.endTime {
      json["end_time"] = .string(AssistantFormat.date(endTime))
    }
    if !ingestion.isMine {
      json["consumer"] = .string(ingestion.consumerNameUnwrapped)
    }
    if let location = ingestion.location {
      json["location"] = .string(location.nameUnwrapped)
    }
    if !ingestion.noteUnwrapped.isEmpty {
      json["note"] = AssistantFormat.text(ingestion.noteUnwrapped, limit: min(500, limits.maxTextCharacters))
    }
    if includingExperience, let experience = ingestion.experience {
      json["experience_id"] = .string(reference(for: experience))
    }
    return .object(json)
  }

  // One page of the request's results with the total, so the model can tell when it has seen all of them
  private func page<Entity: NSManagedObject>(
    of request: NSFetchRequest<Entity>,
    arguments: [String: JSONValue],
    key: String,
    transform: (Entity) -> JSONValue)
    throws -> JSONValue
  {
    let total = try context.count(for: request)
    let offset = arguments.integer("offset", default: 0, in: 0 ... Int(Int32.max))
    request.fetchOffset = offset
    request.fetchLimit = arguments.integer("limit", default: limits.defaultListLength, in: 1 ... limits.maxListLength)
    let results = try context.fetch(request)
    let nextOffset = offset + results.count
    return Self.success([
      "total_matches": .number(Double(total)),
      "offset": .number(Double(offset)),
      "next_offset": nextOffset < total ? .number(Double(nextOffset)) : .null,
      key: .array(results.map(transform)),
    ])
  }

  // The from and to days of a call, as the start of the first day and the start of the day after the last
  private func dayRange(_ arguments: [String: JSONValue]) throws -> (from: Date?, before: Date?) {
    let from = try arguments.day("from")
    let to = try arguments.day("to").flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0) }
    if let from, let to, to <= from {
      throw ArgumentError("'to' can't be before 'from'.")
    }
    return (from, to)
  }

}
