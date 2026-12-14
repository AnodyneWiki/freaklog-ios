import CoreData

// Deleting ingestions has effects outside CoreData: sent webhook messages are removed.
// Delete ingestions, timed notes and experiences through here.
// The local delete happens right away; the network cleanup runs afterwards in the background.
@MainActor
enum IngestionDeletion {
    struct Request {
        private let selectedID: NSManagedObjectID
        let name: String
        let date: Date?
        let amount: String

        init(_ ingestion: Ingestion) {
            selectedID = ingestion.objectID
            name = ingestion.substanceDisplayName
            date = ingestion.time
            if let dose = ingestion.doseUnwrapped {
                amount = dose.doseDescription(
                    units: ingestion.customUnit?.unitUnwrapped ?? ingestion.unitsUnwrapped,
                    isEstimate: ingestion.isEstimate,
                    standardDeviation: ingestion.estimatedDoseStandardDeviationUnwrapped
                )
            } else {
                amount = String(localized: "Unknown amount")
            }
        }

        func isAbout(_ ingestion: Ingestion) -> Bool {
            selectedID == ingestion.objectID
        }

        func requiresConfirmation(preferenceEnabled: Bool) -> Bool {
            preferenceEnabled
        }

        func resolve(in context: NSManagedObjectContext) throws -> [Ingestion] {
            guard let ingestion = try? context.existingObject(with: selectedID) as? Ingestion,
                  !ingestion.isDeleted else {
                throw DeletionError.entriesChanged
            }
            return [ingestion]
        }
    }

    private enum DeletionError: LocalizedError {
        case entriesChanged

        var errorDescription: String? {
            String(localized: "This ingestion changed. Review it before deleting.")
        }
    }

    @discardableResult
    static func delete(_ request: Request) async -> Bool {
        await delete { context in
            try request.resolve(in: context)
        }
    }

    @discardableResult
    static func delete(timedNote: TimedNote) async -> Bool {
        await delete(timedNote as NSManagedObject)
    }

    @discardableResult
    static func delete(experience: Experience) async -> Bool {
        await delete(experience as NSManagedObject)
    }

    @discardableResult
    static func delete(customUnit: CustomUnit) async -> Bool {
        await delete(customUnit as NSManagedObject)
    }

    static let failureNotification = Notification.Name("JournalDeletionFailed")

    private static func delete(_ object: NSManagedObject) async -> Bool {
        guard !object.isDeleted else { return true }
        return await delete { context in [try PersistenceController.journalObject(object, in: context)] }
    }

    private static func delete(resolve: (NSManagedObjectContext) throws -> [NSManagedObject]) async -> Bool {
        do {
            let context = try PersistenceController.shared.journalEditContext()
            try PersistenceController.withJournalStoreWrite {
                let rootObjects = try resolve(context)
                var ingestions: [Ingestion] = []
                var notes: [TimedNote] = []
                for object in rootObjects {
                    switch object {
                    case let ingestion as Ingestion:
                        ingestions.append(ingestion)
                    case let note as TimedNote:
                        notes.append(note)
                    case let experience as Experience:
                        ingestions += experience.ingestionsSorted
                        notes += experience.timedNotesSorted
                    case let unit as CustomUnit:
                        ingestions += unit.ingestionsUnwrapped
                    default:
                        break
                    }
                }
                WebhookManager.stageMessageDeletion(for: ingestions, timedNotes: notes, in: context)
                rootObjects.forEach(context.delete)
                try PersistenceController.saveJournalChanges(in: context)
            }
            didDelete()
            return true
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? String(localized: "Couldn’t delete journal data")
            NotificationCenter.default.post(name: failureNotification, object: message)
            return false
        }
    }

    static func didDelete() {
        Task {
            if !(await WebhookManager.shared.retryPendingDeletions()) {
                NotificationCenter.default.post(name: failureNotification, object: "Webhook cleanup will retry")
            }
        }
    }
}
