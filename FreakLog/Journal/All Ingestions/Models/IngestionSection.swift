import CoreData
import Foundation

struct IngestionSection: Identifiable {
    // Ingestions and timed notes of a day are listed together, the newest first
    enum Item: Identifiable {
        case ingestion(Ingestion)
        case timedNote(TimedNote)

        var id: NSManagedObjectID {
            switch self {
            case .ingestion(let ingestion): ingestion.objectID
            case .timedNote(let timedNote): timedNote.objectID
            }
        }

        // Notes have no substance
        var substanceName: String? {
            if case .ingestion(let ingestion) = self { ingestion.substanceNameUnwrapped } else { nil }
        }

        var time: Date {
            switch self {
            case .ingestion(let ingestion): ingestion.timeUnwrapped
            case .timedNote(let timedNote): timedNote.timeUnwrapped
            }
        }

        var experience: Experience? {
            switch self {
            case .ingestion(let ingestion): ingestion.experience
            case .timedNote(let timedNote): timedNote.experience
            }
        }
    }

    let id: String // Start of day date string
    let date: Date
    var items: [Item]

    // The experience of the day's newest entry: the day's experience with One Experience per Day
    var latestExperience: Experience? {
        items.lazy.compactMap(\.experience).first
    }
}
