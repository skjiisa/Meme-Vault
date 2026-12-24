// Run from the repo root on macOS with Xcode installed:
//   work=$(mktemp -d)
//   xcrun swiftc -default-isolation MainActor "Meme Vault/Models/"*.swift \
//     "Meme Vault/Common/Logging.swift" Tools/StorageChecks.swift -o "$work/check" && "$work/check"
// Expected SwiftData diagnostics include a blocked open and read-only save errors.

import Foundation
import SwiftData

@main
struct StorageChecks {
    @MainActor
    static func main() throws {
        let files = FileManager.default
        let folder = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: folder) }

        let url = folder.appending(path: "test.store")
        let schema = Schema(versionedSchema: SchemaV1.self)
        let writable = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        let readOnly = ModelConfiguration(schema: schema, url: url, allowsSave: false, cloudKitDatabase: .none)

        let originalID = try autoreleasepool {
            let store = LocalStore.open(configuration: writable)!
            let context = store.mainContext
            let original = OrgContext(name: "Original")
            try context.saveChanges {
                context.insert(original)
                let skip = PhotoSkip(assetLocalID: "skipped")
                skip.context = original
                context.insert(skip)
                let trash = PendingDelete(assetLocalID: "trashed")
                trash.context = original
                context.insert(trash)
            }
            return original.uuid
        }

        // Block only the synthetic store's directory and retry at the same URL.
        try files.setAttributes([.posixPermissions: 0o000], ofItemAtPath: folder.path)
        let unavailable = LocalStore.open(configuration: writable)
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        precondition(unavailable == nil)

        try autoreleasepool {
            let store = LocalStore.open(configuration: readOnly)!
            let context = store.mainContext
            let original = try context.fetch(FetchDescriptor<OrgContext>()).first!
            precondition(original.uuid == originalID)
            let skip = original.skips.first!
            let trash = original.pendingDeletes.first!

            func expectRollback(_ action: () throws -> Void) throws {
                do {
                    try action()
                    fatalError("Expected a save error")
                } catch {
                    precondition(!context.hasChanges)
                    let saved = try context.fetch(FetchDescriptor<OrgContext>())
                    precondition(saved == [original] && !original.isDeleted)
                    precondition(original.name == "Original" && !original.autoSortAlbumsByCount)
                    precondition(original.albumLocalIDs.isEmpty && original.pinnedAlbumLocalIDs.isEmpty)
                    precondition(original.sourceKind == .allPhotos && original.sourceAlbumLocalID == nil)
                    let skips = try context.fetch(FetchDescriptor<PhotoSkip>())
                    let entries = try context.fetch(FetchDescriptor<PendingDelete>())
                    precondition(skips == [skip] && original.skips == skips && !skip.isDeleted)
                    precondition(entries == [trash] && original.pendingDeletes == entries && !trash.isDeleted)
                }
            }

            try expectRollback { _ = try context.ensureDefaultContext { ["album"] } }
            try expectRollback { try context.saveChanges { context.insert(OrgContext(name: "New")) } }
            try expectRollback {
                try context.saveChanges {
                    original.name = "Changed"
                    original.albumLocalIDs = ["destination"]
                    original.pinnedAlbumLocalIDs = ["pinned"]
                    original.sourceKind = .album
                    original.sourceAlbumLocalID = "source"
                }
            }
            try expectRollback { try context.saveChanges { original.autoSortAlbumsByCount = true } }
            try expectRollback { try context.saveChanges { context.delete(skip) } }
            try expectRollback { try context.saveChanges { context.delete(trash) } }
            try expectRollback { try context.moveToTrash(skip) }
            try expectRollback { try context.clearTrashEntries([trash.persistentModelID]) }
            try expectRollback { try context.saveChanges { context.delete(original) } }

            // A failed preflight must leave unrelated unsaved work alone.
            original.name = "Pending"
            do {
                try context.saveChanges { fatalError("Mutation ran after a failed preflight") }
                fatalError("Expected a preflight error")
            } catch {
                precondition(original.name == "Pending" && context.hasChanges)
                context.rollback()
            }
        }

        let store = LocalStore.open(configuration: writable)!
        let context = store.mainContext
        let id = try context.ensureDefaultContext { ["album"] }
        let retryID = try context.ensureDefaultContext { fatalError("Duplicate setup") }
        precondition(id == retryID)
        let original = try context.fetch(FetchDescriptor<OrgContext>()).first { $0.uuid == originalID }!
        let snapshot: Set = [original.pendingDeletes.first!.persistentModelID]
        try context.moveToTrash(original.skips.first!)
        try context.clearTrashEntries(snapshot)
        try context.clearTrashEntries(snapshot)

        let reader = ModelContext(store)
        let contexts = try reader.fetch(FetchDescriptor<OrgContext>())
        precondition(contexts.count == 2 && contexts.first { $0.isDefault }?.uuid == id)
        let saved = contexts.first { $0.uuid == originalID }!
        precondition(saved.skips.isEmpty && saved.pendingDeletes.map(\.assetLocalID) == ["skipped"])
        print("PASS: open retry, rollback, preflight, default setup, skip transfer and scoped trash cleanup")
    }
}
