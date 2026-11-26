import CoreData

// Deleting ingestions has effects outside CoreData: sent webhook messages are removed and
// leaderboard servers are told about the deletion. Delete ingestions, timed notes and experiences through here.
// The local delete happens right away; the network cleanup runs afterwards in the background.
@MainActor
enum IngestionDeletion {
    @discardableResult
    static func delete(ingestions: [Ingestion]) async -> Bool {
        await delete(ingestions)
    }

    @discardableResult
    static func delete(timedNote: TimedNote) async -> Bool {
        await delete([timedNote])
    }

    @discardableResult
    static func delete(experience: Experience) async -> Bool {
        await delete([experience])
    }

    @discardableResult
    static func delete(customUnit: CustomUnit) async -> Bool {
        await delete([customUnit])
    }

    private static func delete(_ objects: [NSManagedObject]) async -> Bool {
        do {
            try PersistenceController.beginJournalOperation()
            defer { PersistenceController.endJournalOperation() }
            let ids = objects.filter { !$0.isDeleted }.map(\.objectID)
            let identifiers: [UUID] = try await PersistenceController.shared.container.performBackgroundTask { context in
                try PersistenceController.withJournalStoreWrite {
                    let rootObjects = try ids.map { try context.existingObject(with: $0) }.filter { !$0.isDeleted }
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
                    let identifiers = ingestions.compactMap(\.identifier)
                    WebhookManager.stageMessageDeletion(for: ingestions, timedNotes: notes, in: context)
                    rootObjects.forEach(context.delete)
                    try PersistenceController.saveJournalChanges(in: context)
                    return identifiers
                }
            }
            didDelete(identifiers: identifiers)
            return true
        } catch {
            print("Journal deletion failed: \(error)")
            return false
        }
    }

    static func didDelete(identifiers: [UUID]) {
        Task {
            async let webhooks = WebhookManager.shared.retryPendingDeletions()
            async let leaderboards: Void = LeaderboardSyncManager.shared.notifyDeletion(identifiers: identifiers)
            _ = await (webhooks, leaderboards)
        }
    }
}
