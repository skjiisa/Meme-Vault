import SwiftData
import Testing

@MainActor
struct SortSessionTests {
    private let container: ModelContainer
    private let context: OrgContext
    private let evaluator = ContextEvaluator()
    private let session: SortSessionViewModel

    init() throws {
        container = try makeTestContainer()
        context = OrgContext(name: "Travel")
        context.albumLocalIDs = ["places"]
        container.mainContext.insert(context)
        try container.mainContext.save()

        // Keep prewarm on the cache path and carousel movement off PhotoKit.
        evaluator.noteAdded(asset: "sorted", to: "places")
        session = SortSessionViewModel(
            context: context,
            modelContext: container.mainContext,
            evaluator: evaluator,
            resolveCurrentAsset: { _ in nil }
        )
    }

    @Test func countOrderFreezesPerContextButCountsStayCurrent() {
        let small = AlbumInfo(id: "a", title: "A", assetCount: 1)
        let large = AlbumInfo(id: "b", title: "B", assetCount: 5)
        let initial = SortSessionViewModel.frozenCountOrder([small, large], contextID: context.persistentModelID)
        #expect(initial == [large, small])

        let grown = small.adjustingCount(by: 10)
        let emptied = large.adjustingCount(by: -7)
        #expect(grown == AlbumInfo(id: "a", title: "A", assetCount: 11))
        #expect(emptied == AlbumInfo(id: "b", title: "B", assetCount: 0))
        let updated = SortSessionViewModel.frozenCountOrder([grown, emptied], contextID: context.persistentModelID)
        #expect(updated == [emptied, grown])

        let other = OrgContext(name: "Family")
        let fresh = SortSessionViewModel.frozenCountOrder([emptied, grown], contextID: other.persistentModelID)
        #expect(fresh == [grown, emptied])
    }

    @Test func queueExcludesSatisfiedSkippedAndPendingAssetsInSourceOrder() async throws {
        let skip = PhotoSkip(assetLocalID: "skipped")
        skip.context = context
        let deletion = PendingDelete(assetLocalID: "trash")
        deletion.context = context
        container.mainContext.insert(skip)
        container.mainContext.insert(deletion)
        try container.mainContext.save()

        let pool = AssetQueue(assetLocalIDs: ["skipped", "z", "sorted", "a", "trash"])
        await session.updateQueue(from: pool)
        #expect(session.queue == ["z", "a"])
        #expect(session.currentAssetID == "z")
        #expect(session.progressText == "4 of 5")

        session.showAsset(id: "a")
        session.showAsset(id: "missing")
        #expect(session.currentAssetID == "a")
        #expect(session.progressText == "5 of 5")
    }

    @Test func missingSourceAlbumClearsTheQueueAndPosition() async {
        await session.updateQueue(from: AssetQueue(assetLocalIDs: ["z", "a"]))
        session.showAsset(id: "a")
        #expect(session.index == 1)

        // A missing source ID exits before any collection or asset fetch.
        context.sourceKind = .album
        let pool = AssetSource.queue(for: context)
        #expect(pool.isEmpty)
        await session.updateQueue(from: pool)
        #expect(session.queue.isEmpty)
        #expect(session.totalAssetsInPool == 0)
        #expect(session.index == 0)
        #expect(session.currentAssetID == nil)
    }

    @Test func refreshKeepsTheActivePhotoDuringMultiSelectThenDropsItWhenSatisfied() async {
        await session.updateQueue(from: AssetQueue(assetLocalIDs: ["z", "a", "b"]))
        session.showAsset(id: "a")
        session.isMultiSelectActive = true
        evaluator.noteAdded(asset: "a", to: "places")

        let changed = AssetQueue(assetLocalIDs: ["new", "z", "a", "sorted", "b"])
        await session.updateQueue(from: changed)
        #expect(session.queue == ["new", "z", "a", "b"])
        #expect(session.currentAssetID == "a")
        #expect(session.index == 2)

        session.isMultiSelectActive = false
        await session.updateQueue(from: changed)
        #expect(session.queue == ["new", "z", "b"])
        #expect(session.currentAssetID == "new")
    }

    @Test func undoRestoresBatchesInSourceOrderAndRevertsOnlyTheLastAction() async throws {
        let pool = AssetQueue(assetLocalIDs: ["z", "b", "x", "a", "c"])
        await session.updateQueue(from: pool)
        session.enterBulkMode()
        session.setBulkSelection(["b", "a"])
        await session.bulkSkip()
        #expect(session.queue == ["z", "x", "c"])
        #expect(session.bulkSelectedIDs.isEmpty)
        #expect(Set(context.skips.map(\.assetLocalID)) == ["a", "b"])

        session.setBulkSelection(["z", "c"])
        await session.bulkQueueDelete()
        #expect(session.queue == ["x"])
        #expect(session.bulkSelectedIDs.isEmpty)
        #expect(Set(context.pendingDeletes.map(\.assetLocalID)) == ["z", "c"])
        let beforeUndo = ModelContext(container)
        #expect(try beforeUndo.fetchCount(FetchDescriptor<PendingDelete>()) == 2)
        #expect(try beforeUndo.fetchCount(FetchDescriptor<PhotoSkip>()) == 2)
        session.exitBulkMode()

        await session.undo()
        #expect(session.queue == ["z", "x", "c"])
        #expect(session.currentAssetID == "z")
        #expect(session.canUndo)
        let afterDeleteUndo = ModelContext(container)
        #expect(try afterDeleteUndo.fetchCount(FetchDescriptor<PendingDelete>()) == 0)
        #expect(try afterDeleteUndo.fetchCount(FetchDescriptor<PhotoSkip>()) == 2)

        session.showAsset(id: "c")
        await session.undo()
        #expect(session.queue == pool.assetLocalIDs)
        #expect(session.currentAssetID == "b")
        #expect(!session.canUndo)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<PhotoSkip>()) == 0)
    }

    @Test func undoLimitDropsTheOldestActionButKeepsItsSkip() async throws {
        let ids = (0...50).map { "photo-\($0)" }
        await session.updateQueue(from: AssetQueue(assetLocalIDs: ids))
        session.enterBulkMode()
        for id in ids {
            session.setBulkSelection([id])
            await session.bulkSkip()
        }
        #expect(session.queue.isEmpty)
        #expect(session.undoStack.count == 50)

        for _ in 0..<50 {
            await session.undo()
        }
        #expect(!session.canUndo)
        #expect(session.queue == Array(ids.dropFirst()))
        let remaining = try ModelContext(container).fetch(FetchDescriptor<PhotoSkip>())
        #expect(remaining.map(\.assetLocalID) == ["photo-0"])
    }
}
