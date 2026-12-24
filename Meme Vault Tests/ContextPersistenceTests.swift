import SwiftData
import Testing

@MainActor
func makeTestContainer() throws -> ModelContainer {
    let schema = Schema(versionedSchema: SchemaV1.self)
    let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
    return try ModelContainer(for: schema, migrationPlan: MemeVaultMigrationPlan.self, configurations: configuration)
}

@MainActor
struct ContextPersistenceTests {
    @Test func skipsAndPendingDeletesCascadeOnlyWithTheirParent() throws {
        let container = try makeTestContainer()
        let writer = container.mainContext
        for name in ["Travel", "Family"] {
            let context = OrgContext(name: name)
            writer.insert(context)
            let skip = PhotoSkip(assetLocalID: "shared-skip")
            skip.context = context
            writer.insert(skip)
            let deletion = PendingDelete(assetLocalID: "shared-trash")
            deletion.context = context
            writer.insert(deletion)
        }
        try writer.save()

        // Refetch in new contexts so the checks observe persisted relationships.
        let editor = ModelContext(container)
        let contexts = try editor.fetch(FetchDescriptor<OrgContext>())
        let travel = try #require(contexts.first { $0.name == "Travel" })
        #expect(travel.skips.map(\.assetLocalID) == ["shared-skip"])
        #expect(travel.pendingDeletes.map(\.assetLocalID) == ["shared-trash"])
        editor.delete(travel)
        try editor.save()

        let reader = ModelContext(container)
        let skips = try reader.fetch(FetchDescriptor<PhotoSkip>())
        let deletions = try reader.fetch(FetchDescriptor<PendingDelete>())
        #expect(skips.map(\.assetLocalID) == ["shared-skip"])
        #expect(skips.map { $0.context?.name } == ["Family"])
        #expect(deletions.map(\.assetLocalID) == ["shared-trash"])
        #expect(deletions.map { $0.context?.name } == ["Family"])
    }
}
