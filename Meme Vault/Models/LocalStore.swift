import Foundation
import SwiftData
import os

enum LocalStore {
    /// Retry always opens the same store with the same migration plan.
    static func open(configuration: ModelConfiguration? = nil) -> ModelContainer? {
        let schema = Schema(versionedSchema: SchemaV1.self)
        do {
            return try ModelContainer(
                for: schema,
                migrationPlan: MemeVaultMigrationPlan.self,
                configurations: configuration ?? ModelConfiguration(schema: schema)
            )
        } catch {
            Logger.app.error("Could not open local storage (code \((error as NSError).code))")
            return nil
        }
    }
}

extension ModelContext {
    /// Keep the mutation and save synchronous. A rollback affects the whole
    /// context, so finish any earlier work before starting this action.
    @MainActor
    func saveChanges(_ change: () -> Void) throws {
        if hasChanges { try save() }
        change()
        do {
            try save()
        } catch {
            rollback()
            throw error
        }
    }

    @MainActor
    func ensureDefaultContext(albumIDs: () -> [String]) throws -> UUID {
        // The view's query may not have observed a previous setup attempt yet.
        // A failed fetch must never be interpreted as an empty store.
        var defaults = FetchDescriptor<OrgContext>(predicate: #Predicate { $0.isDefault })
        defaults.fetchLimit = 1
        if let existing = try fetch(defaults).first { return existing.uuid }

        let context = OrgContext(name: "Unsorted", isDefault: true)
        context.albumLocalIDs = albumIDs()
        try saveChanges { insert(context) }
        return context.uuid
    }

    @MainActor
    func moveToTrash(_ skip: PhotoSkip) throws {
        try saveChanges {
            let pending = PendingDelete(assetLocalID: skip.assetLocalID)
            pending.context = skip.context
            insert(pending)
            delete(skip)
        }
    }

    /// A Photos confirmation can outlive the original query results. Only
    /// remove rows included in that request, even on a later cleanup retry.
    @MainActor
    func clearTrashEntries(_ ids: Set<PersistentIdentifier>) throws {
        let entries = try fetch(FetchDescriptor<PendingDelete>())
        try saveChanges {
            for entry in entries where ids.contains(entry.persistentModelID) {
                delete(entry)
            }
        }
    }
}
