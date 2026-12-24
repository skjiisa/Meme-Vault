//
//  SortSessionViewModel.swift
//  Meme Vault
//
//  Drives the sort screen: holds the queue of unsorted assets for a context,
//  the current asset, applies user actions (toggle album, skip, delete), and
//  refreshes membership state.
//

import Foundation
import os
import Photos
import SwiftData
import SwiftUI
import UIKit

@MainActor
@Observable
final class SortSessionViewModel {

    // MARK: - State

    private(set) var queue: [String] = []           // remaining asset localIDs
    private(set) var index: Int = 0                 // pointer into queue
    private(set) var totalAssetsInPool: Int = 0

    /// Position of every asset in the full source pool (its original order). The
    /// queue is always a subset of the pool in this order, so an undone item can
    /// be re-inserted where it originally was rather than at the scroll position.
    private var poolRank: [String: Int] = [:]
    private(set) var isLoading: Bool = true

    enum QueueState {
        case loading, emptySource, noDestinations, complete, unavailable, sorting
    }

    var queueState: QueueState {
        if isLoading { return .loading }
        if totalAssetsInPool == 0 { return .emptySource }
        // The evaluator considers an asset satisfied when there are no destinations.
        // An empty queue in that case means setup is needed.
        if albumInfos.isEmpty { return .noDestinations }
        if queue.isEmpty { return .complete }
        return currentAsset == nil ? .unavailable : .sorting
    }

    /// Current asset (resolved from localID).
    private(set) var currentAsset: PHAsset?

    /// Whether the current asset is favorited.
    private(set) var isFavorite: Bool = false

    /// Per-album membership for the current asset.
    private(set) var memberships: [AlbumMembership] = []

    /// Undo history stack (most recent action last). Capped at 50 entries.
    private(set) var undoStack: [SortAction] = []

    /// When true, album taps don't auto-advance.
    var isMultiSelectActive: Bool = false

    /// Bulk sort mode: select multiple photos, then tap an album to add them all.
    private(set) var isBulkMode: Bool = false
    private(set) var bulkSelectedIDs: Set<String> = []

    /// Non-context albums selected via the "Other Albums" sheet for the current photo.
    private(set) var extraAlbumIDs: Set<String> = []

    /// Shown when the user tries to save with only extra (non-context) albums selected.
    var showExtraOnlyAlert: Bool = false

    /// Last user-facing write failure. `writeErrorToken` increments on each
    /// report so the UI can detect a fresh failure even when the message repeats.
    private(set) var writeErrorMessage: String?
    private(set) var writeErrorToken: Int = 0

    /// Whether movement animations should be suppressed for accessibility.
    private var reduceMotion: Bool { UIAccessibility.isReduceMotionEnabled }

    /// Animation for queue insert/remove, honoring Reduce Motion (nil = instant).
    private var queueAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.3)
    }

    /// Record a write failure for the UI to surface. `count`/`noun` build a concise
    /// message; the string overload sets one verbatim.
    private func reportWriteFailure(count: Int, noun: String) {
        guard count > 0 else { return }
        reportWriteFailure("Couldn't update \(count) \(noun)\(count == 1 ? "" : "s"). Please try again.")
    }

    private func reportWriteFailure(_ message: String) {
        writeErrorMessage = message
        writeErrorToken += 1
    }

    func clearWriteError() { writeErrorMessage = nil }

    /// Cached snapshot of the context's destination albums. Recomputed on
    /// queue rebuild (and on explicit refresh). Per-tap toggles patch this
    /// list locally so the album grid doesn't have to re-fetch from PhotoKit.
    private(set) var albumInfos: [AlbumInfo] = []

    /// Cached snapshot of extra (non-context) albums currently surfaced in
    /// the grid for the active asset.
    private(set) var extraAlbumInfos: [AlbumInfo] = []

    /// Cached snapshot of pinned (non-destination) albums. Always visible in
    /// the sort grid with reduced opacity.
    private(set) var pinnedAlbumInfos: [AlbumInfo] = []

    /// Destination albums (a subset of `albumInfos`) whose grid cells start
    /// multi-select on tap rather than sorting immediately. Drives per-cell tap
    /// routing; refreshed alongside `albumInfos` and on `setMultiSelect`.
    private(set) var multiSelectAlbumIDs: Set<String> = []

    /// Photos added to each album during this app run, most recent first.
    /// Album preview grids show these at the front regardless of creation
    /// date; the next launch falls back to natural (creation-date) order.
    private(set) var recentAddsByAlbum: [String: [String]] = [:]

    /// App-lifetime backing for `recentAddsByAlbum`, shared across sort
    /// sessions so re-entering the screen keeps the session's ordering.
    private static var sessionRecentAdds: [String: [String]] = [:]

    /// Destination-album order per context, frozen for the app run so sorting
    /// items doesn't reshuffle the grid mid-flow. The next launch re-evaluates
    /// counts from scratch.
    private static var frozenAlbumOrder: [PersistentIdentifier: [String]] = [:]

    /// One direction per album. Keep the original direction on failed undo
    /// so a retry can replay just the remaining inverse operations.
    struct AlbumEdit {
        let albumID: String
        let adding: Bool
        let photoIDs: [String]
    }

    enum SortAction {
        case sorted(localID: String, albumID: String)
        case albumEdits([AlbumEdit], restoreIDs: Set<String>)
        case skipped(localIDs: [String])
        case queuedDelete(localIDs: [String])
    }

    // PhotoKit suspends on each write. Another tap mustn't commit the same
    // pending edits twice or pop history while an undo is still in flight.
    private var isWriting = false
    var canUndo: Bool { !isWriting && !undoStack.isEmpty }

    private func beginWrite() -> Bool {
        guard !isWriting else {
            heroDepartedID = nil
            reportWriteFailure("A change is still saving. Please try again.")
            return false
        }
        isWriting = true
        return true
    }

    private func pushUndo(_ action: SortAction) {
        undoStack.append(action)
        if undoStack.count > 50 { undoStack.removeFirst() }
    }

    /// Albums pending addition in multi-select mode (committed on deactivate).
    private(set) var multiSelectAdds: Set<String> = []
    /// Albums pending removal in multi-select mode (committed on deactivate).
    private(set) var multiSelectRemoves: Set<String> = []

    // MARK: - Dependencies

    let context: OrgContext
    private let modelContext: ModelContext
    private let evaluator: ContextEvaluator
    private let resolveCurrentAsset: (String) -> PHAsset?

    convenience init(context: OrgContext, modelContext: ModelContext) {
        self.init(
            context: context,
            modelContext: modelContext,
            evaluator: ContextEvaluator(),
            resolveCurrentAsset: AlbumService.asset(for:)
        )
    }

    init(
        context: OrgContext,
        modelContext: ModelContext,
        evaluator: ContextEvaluator,
        resolveCurrentAsset: @escaping (String) -> PHAsset?
    ) {
        self.context = context
        self.modelContext = modelContext
        self.evaluator = evaluator
        self.resolveCurrentAsset = resolveCurrentAsset
        self.recentAddsByAlbum = Self.sessionRecentAdds
    }

    // MARK: - Lifecycle

    func start() async {
        // For the default context, refresh its album list from the full library.
        if context.isDefault {
            refreshDefaultAlbums()
        }
        await rebuildQueue()
    }

    /// Refreshes the default context's albumLocalIDs from all user albums.
    private func refreshDefaultAlbums() {
        let allAlbums = AlbumService.listUserAlbums()
        let newIDs = allAlbums.map(\.id)
        guard newIDs != context.albumLocalIDs else { return }
        context.albumLocalIDs = newIDs
        try? modelContext.save()
    }

    /// Drops SwiftData records that reference PhotoKit objects which no longer
    /// exist: skips / pending-deletes whose asset was deleted outside the app
    /// (otherwise they'd silently shrink the queue forever), and — for non-default
    /// contexts — destination / pinned albums that were deleted (which would
    /// linger as permanent zero-count cells). The default context re-syncs its
    /// album list from the library separately, so its albums aren't pruned here.
    private func pruneStaleRecords() {
        var changed = false

        let recordIDs = Set(context.skips.map(\.assetLocalID) + context.pendingDeletes.map(\.assetLocalID))
        if !recordIDs.isEmpty {
            let liveAssetIDs = Set(AlbumService.assets(for: Array(recordIDs)).map(\.localIdentifier))
            let staleSkips = context.skips.filter { !liveAssetIDs.contains($0.assetLocalID) }
            let staleDeletes = context.pendingDeletes.filter { !liveAssetIDs.contains($0.assetLocalID) }
            for skip in staleSkips { modelContext.delete(skip); changed = true }
            for pd in staleDeletes { modelContext.delete(pd); changed = true }
        }

        if !context.isDefault {
            let referenced = context.albumLocalIDs + context.pinnedAlbumLocalIDs
            if !referenced.isEmpty {
                let liveAlbumIDs = Set(AlbumService.collections(for: referenced).map(\.localIdentifier))
                let prunedAlbums = context.albumLocalIDs.filter(liveAlbumIDs.contains)
                if prunedAlbums != context.albumLocalIDs { context.albumLocalIDs = prunedAlbums; changed = true }
                let prunedPinned = context.pinnedAlbumLocalIDs.filter(liveAlbumIDs.contains)
                if prunedPinned != context.pinnedAlbumLocalIDs { context.pinnedAlbumLocalIDs = prunedPinned; changed = true }
                // Keep the multi-select marker a subset of the (now pruned) destinations.
                let prunedMulti = context.multiSelectAlbumLocalIDs.filter(liveAlbumIDs.contains)
                if prunedMulti != context.multiSelectAlbumLocalIDs { context.multiSelectAlbumLocalIDs = prunedMulti; changed = true }
            }
        }

        if changed { try? modelContext.save() }
    }

    /// Recomputes the queue from PhotoKit + skip/pending-delete state.
    /// Full rebuild: invalidates evaluator cache, re-fetches source pool, and
    /// refreshes album metadata. Used on first load, context edit, and view
    /// reappear.
    func rebuildQueue() async {
        isLoading = true
        evaluator.invalidate()

        // Refresh default context albums on every rebuild (handles external changes).
        if context.isDefault {
            refreshDefaultAlbums()
        }

        pruneStaleRecords()

        // Read the SwiftData-backed inputs on the main actor, then run the
        // (potentially huge) pool enumeration off it so it doesn't freeze the UI.
        let sourceKind = context.sourceKind
        let sourceAlbumLocalID = context.sourceAlbumLocalID
        let pool = await Task.detached(priority: .userInitiated) {
            AssetSource.queue(sourceKind: sourceKind, sourceAlbumLocalID: sourceAlbumLocalID)
        }.value

        await updateQueue(from: pool)

        // Refresh cached album metadata (counts, titles) — done here rather
        // than on every body recomputation so per-tap renders stay cheap.
        refreshAlbumInfos()
        refreshPinnedAlbumInfos()
        refreshExtraAlbumInfos()

        self.isLoading = false
        refreshCurrent()
    }

    /// Apply the same filtering and position rules on initial load and reappearance.
    func updateQueue(from pool: AssetQueue) async {
        totalAssetsInPool = pool.count

        // Warm the membership cache off the main actor before the satisfaction
        // loop below, so each album isn't fetched synchronously on first touch.
        await evaluator.prewarm(albumIDs: context.albumLocalIDs + context.pinnedAlbumLocalIDs)

        let skipIDs = Set(context.skips.map(\.assetLocalID))
        let deleteIDs = Set(context.pendingDeletes.map(\.assetLocalID))

        // Filter out already-satisfied / skipped / pending-delete assets.
        var remaining: [String] = []
        remaining.reserveCapacity(pool.count)
        let allLocalIDs = pool.assetLocalIDs
        poolRank = Dictionary(allLocalIDs.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })

        let activeID = currentAssetID
        for id in allLocalIDs {
            if skipIDs.contains(id) || deleteIDs.contains(id) { continue }
            if !evaluator.isSatisfied(assetID: id, in: context) {
                remaining.append(id)
            } else if isMultiSelectActive && id == activeID {
                remaining.append(id)
            }
        }

        self.queue = remaining
        if let activeID, let newIndex = remaining.firstIndex(of: activeID) {
            self.index = newIndex
        } else {
            self.index = 0
        }
    }

    /// Rebuilds the cached `albumInfos` from PhotoKit. Heavy — does one fetch
    /// per destination album to read its count — so it's only called on
    /// queue rebuild or after an external library change.
    private func refreshAlbumInfos() {
        let collections = AlbumService.collections(for: context.albumLocalIDs)
        let byID = Dictionary(uniqueKeysWithValues: collections.map {
            ($0.localIdentifier, AlbumInfo(collection: $0))
        })
        var infos = context.albumLocalIDs.compactMap { byID[$0] }
        if context.autoSortAlbumsByCount {
            infos = Self.frozenCountOrder(infos, contextID: context.persistentModelID)
        }
        albumInfos = infos
        multiSelectAlbumIDs = Set(context.multiSelectAlbumLocalIDs)
    }

    /// Set whether a destination album starts multi-select on tap (vs sorting
    /// immediately). Persists the change and refreshes the grid. No-op for albums
    /// that aren't destinations.
    func setMultiSelect(_ albumID: String, multiSelect: Bool) {
        guard context.albumLocalIDs.contains(albumID) else { return }
        var ids = context.multiSelectAlbumLocalIDs
        let isMember = ids.contains(albumID)
        if multiSelect, !isMember {
            ids.append(albumID)
        } else if !multiSelect, isMember {
            ids.removeAll { $0 == albumID }
        } else {
            return
        }
        context.multiSelectAlbumLocalIDs = ids
        try? modelContext.save()
        multiSelectAlbumIDs = Set(ids)
        Haptics.tap()
    }

    /// Sort by count (most to least), but freeze the result per context for
    /// the app run: re-sorting mid-session would shuffle albums under the
    /// user's fingers while they sort. Albums that join the context later are
    /// slotted in by count and then frozen too.
    static func frozenCountOrder(_ infos: [AlbumInfo], contextID: PersistentIdentifier) -> [AlbumInfo] {
        guard let order = frozenAlbumOrder[contextID] else {
            let sorted = infos.sorted { $0.assetCount > $1.assetCount }
            frozenAlbumOrder[contextID] = sorted.map(\.id)
            return sorted
        }
        let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        let sorted = infos.sorted { a, b in
            switch (rank[a.id], rank[b.id]) {
            case let (ra?, rb?): ra < rb
            case (.some, nil): true
            case (nil, .some): false
            case (nil, nil): a.assetCount > b.assetCount
            }
        }
        frozenAlbumOrder[contextID] = sorted.map(\.id)
        return sorted
    }

    private func refreshPinnedAlbumInfos() {
        let contextIDs = Set(context.albumLocalIDs)
        let ids = context.pinnedAlbumLocalIDs.filter { !contextIDs.contains($0) }
        guard !ids.isEmpty else {
            pinnedAlbumInfos = []
            return
        }
        let collections = AlbumService.collections(for: ids)
        let byID = Dictionary(uniqueKeysWithValues: collections.map {
            ($0.localIdentifier, AlbumInfo(collection: $0))
        })
        pinnedAlbumInfos = ids.compactMap { byID[$0] }
    }

    private func refreshExtraAlbumInfos() {
        guard !extraAlbumIDs.isEmpty else {
            extraAlbumInfos = []
            return
        }
        let collections = AlbumService.collections(for: Array(extraAlbumIDs))
        extraAlbumInfos = collections.map { AlbumInfo(collection: $0) }
    }

    // MARK: - Current asset

    private func refreshCurrent() {
        guard index < queue.count else {
            currentAsset = nil
            memberships = []
            extraAlbumIDs = []
            extraAlbumInfos = []
            multiSelectAdds = []
            multiSelectRemoves = []
            return
        }
        let id = queue[index]
        let newAsset = resolveCurrentAsset(id)
        if newAsset?.localIdentifier != currentAsset?.localIdentifier {
            extraAlbumIDs = []
            extraAlbumInfos = []
            multiSelectAdds = []
            multiSelectRemoves = []
        }
        currentAsset = newAsset
        isFavorite = newAsset?.isFavorite ?? false
        recomputeMemberships()
    }

    func recomputeMemberships() {
        guard let asset = currentAsset else {
            if !memberships.isEmpty { memberships = [] }
            return
        }
        var result = evaluator.albumMemberships(for: asset, in: context)
        var seen = Set(result.map(\.id))
        for albumID in context.pinnedAlbumLocalIDs where !seen.contains(albumID) {
            let isMember = evaluator.members(of: albumID).contains(asset.localIdentifier)
            result.append(AlbumMembership(id: albumID, isMember: isMember))
            seen.insert(albumID)
        }
        for albumID in extraAlbumIDs where !seen.contains(albumID) {
            let isMember = evaluator.members(of: albumID).contains(asset.localIdentifier)
            result.append(AlbumMembership(id: albumID, isMember: isMember))
        }
        if isMultiSelectActive {
            result = result.map { m in
                if multiSelectAdds.contains(m.id) {
                    return AlbumMembership(id: m.id, isMember: true)
                } else if multiSelectRemoves.contains(m.id) {
                    return AlbumMembership(id: m.id, isMember: false)
                }
                return m
            }
        }
        if result != memberships {
            memberships = result
        }
    }

    var isSatisfied: Bool {
        guard !memberships.isEmpty else { return false }
        return memberships.contains(where: \.isMember)
    }

    private var isSatisfiedByContextAlbum: Bool {
        let contextIDs = Set(context.albumLocalIDs)
        return memberships.contains { contextIDs.contains($0.id) && $0.isMember }
    }

    /// Local ID of the asset currently shown — drives the carousel's page.
    var currentAssetID: String? {
        index < queue.count ? queue[index] : nil
    }

    /// Jump to the asset with the given local ID. Called when the user pages
    /// the carousel; no-op if the ID isn't in the queue or is already current.
    func showAsset(id: String) {
        guard let target = queue.firstIndex(of: id), target != index else { return }
        index = target
        refreshCurrent()
    }

    var progressText: String {
        let total = totalAssetsInPool
        if queue.isEmpty && context.albumLocalIDs.isEmpty { return "0 of \(total)" }
        let position = queue.isEmpty ? total : total - queue.count + index + 1
        return "\(min(total, max(0, position))) of \(total)"
    }

    // MARK: - Favorite

    func toggleFavorite() async {
        guard let asset = currentAsset, beginWrite() else { return }
        defer { isWriting = false }
        let newValue = !isFavorite
        do {
            try await AlbumService.performFavorite(asset: asset, favorite: newValue)
            if currentAssetID == asset.localIdentifier { isFavorite = newValue }
            Haptics.tap()
        } catch {
            Haptics.warning()
            reportWriteFailure("Couldn't update this favorite. Please try again.")
        }
    }

    // MARK: - Album toggling

    /// Apply the same accounting to a tap, a batch and their inverses.
    /// A membership already in the requested state corrects a stale cache
    /// but contributes neither a count delta nor a new history entry.
    private func writeAlbums(
        _ edits: [AlbumEdit], undoing: Bool = false
    ) async -> (applied: [AlbumEdit], failed: [AlbumEdit]) {
        var applied: [AlbumEdit] = []
        var failed: [AlbumEdit] = []
        for edit in edits {
            let albumID = edit.albumID
            guard let collection = AlbumService.collection(for: albumID) else {
                failed.append(edit)
                continue
            }
            let adding = undoing ? !edit.adding : edit.adding
            var changed: [String] = []
            var failures: [String] = []
            for id in edit.photoIDs {
                guard let asset = AlbumService.asset(for: id) else {
                    failures.append(id)
                    continue
                }
                do {
                    let didChange: Bool
                    if adding {
                        didChange = try await AlbumService.add(asset, to: collection)
                        evaluator.noteAdded(asset: id, to: albumID)
                    } else {
                        didChange = try await AlbumService.remove(asset, from: collection)
                        evaluator.noteRemoved(asset: id, from: albumID)
                    }
                    if didChange { changed.append(id) }
                } catch {
                    failures.append(id)
                    Logger.app.error("Album write failed: \(error.localizedDescription)")
                }
            }
            if !changed.isEmpty {
                applied.append(AlbumEdit(albumID: albumID, adding: adding, photoIDs: changed))
                if adding {
                    noteSessionAdds(changed, albumID: albumID)
                } else {
                    noteSessionRemovals(changed, albumID: albumID)
                }
                applyLocalMembershipChange(albumID: albumID, delta: adding ? changed.count : -changed.count)
            }
            if !failures.isEmpty {
                failed.append(AlbumEdit(albumID: albumID, adding: edit.adding, photoIDs: failures))
            }
        }
        let count = failed.reduce(0) { $0 + $1.photoIDs.count }
        if count > 0 {
            Haptics.warning()
            if undoing {
                reportWriteFailure("Couldn't undo \(count) change\(count == 1 ? "" : "s"). Tap Undo to retry.")
            } else {
                reportWriteFailure(count: count, noun: "album change")
            }
        }
        return (applied, failed)
    }

    /// Toggle the current asset's membership in the given album.
    func toggleAlbum(_ albumLocalID: String) async {
        guard beginWrite() else { return }
        defer { isWriting = false }
        guard let asset = currentAsset else {
            heroDepartedID = nil
            reportWriteFailure("This photo is unavailable.")
            return
        }
        if isMultiSelectActive {
            toggleAlbumPending(albumLocalID, asset: asset)
            return
        }

        let id = asset.localIdentifier
        let adding = !evaluator.members(of: albumLocalID).contains(id)
        let edit = AlbumEdit(albumID: albumLocalID, adding: adding, photoIDs: [id])
        let result = await writeAlbums([edit])
        if !result.applied.isEmpty {
            Haptics.tap()
            if adding && context.albumLocalIDs.contains(albumLocalID) {
                pushUndo(.sorted(localID: id, albumID: albumLocalID))
                finishSort(of: id)
                return
            } else {
                pushUndo(.albumEdits(result.applied, restoreIDs: []))
            }
        }
        if heroDepartedID == id { heroDepartedID = nil }
        recomputeMemberships()
    }

    /// The carousel can move during a PhotoKit write. Only advance when
    /// the photo that was saved is still the one on screen.
    private func finishSort(of id: String) {
        guard evaluator.isSatisfied(assetID: id, in: context) else { return }
        if currentAssetID == id {
            advance(removingCurrent: true)
        } else {
            if heroDepartedID == id { heroDepartedID = nil }
            guard let position = queue.firstIndex(of: id) else { return }
            withAnimation(queueAnimation) {
                queue.remove(at: position)
                if position < index { index -= 1 }
            }
        }
    }

    /// In multi-select mode, toggle pending state without writing to PhotoKit.
    private func toggleAlbumPending(_ albumLocalID: String, asset: PHAsset) {
        let actuallyMember = evaluator.members(of: albumLocalID).contains(asset.localIdentifier)
        if actuallyMember {
            if multiSelectRemoves.contains(albumLocalID) {
                multiSelectRemoves.remove(albumLocalID)
            } else {
                multiSelectRemoves.insert(albumLocalID)
            }
        } else {
            if multiSelectAdds.contains(albumLocalID) {
                multiSelectAdds.remove(albumLocalID)
            } else {
                multiSelectAdds.insert(albumLocalID)
            }
        }
        recomputeMemberships()
        Haptics.tap()
    }

    private func applyLocalMembershipChange(albumID: String, delta: Int) {
        if let i = albumInfos.firstIndex(where: { $0.id == albumID }) {
            albumInfos[i] = albumInfos[i].adjustingCount(by: delta)
        }
        if let i = pinnedAlbumInfos.firstIndex(where: { $0.id == albumID }) {
            pinnedAlbumInfos[i] = pinnedAlbumInfos[i].adjustingCount(by: delta)
        }
        if let i = extraAlbumInfos.firstIndex(where: { $0.id == albumID }) {
            extraAlbumInfos[i] = extraAlbumInfos[i].adjustingCount(by: delta)
        }
    }

    /// Record photos added to an album this session so its preview grid can
    /// surface them first, ahead of the natural creation-date order.
    private func noteSessionAdds(_ ids: [String], albumID: String) {
        guard !ids.isEmpty else { return }
        var list = Self.sessionRecentAdds[albumID] ?? []
        list.removeAll { ids.contains($0) }
        list.insert(contentsOf: ids, at: 0)
        Self.sessionRecentAdds[albumID] = list
        recentAddsByAlbum = Self.sessionRecentAdds
    }

    private func noteSessionRemovals(_ ids: [String], albumID: String) {
        guard !ids.isEmpty, var list = Self.sessionRecentAdds[albumID] else { return }
        list.removeAll { ids.contains($0) }
        Self.sessionRecentAdds[albumID] = list
        recentAddsByAlbum = Self.sessionRecentAdds
    }

    func activateMultiSelect() async {
        // Flip the mode immediately for instant UI feedback; the non-context
        // album list populates a beat later once the (off-main) fetch returns.
        isMultiSelectActive = true
        let contextIDs = Set(context.albumLocalIDs)
        let pinnedIDs = Set(context.pinnedAlbumLocalIDs)
        let allAlbums = await Task.detached(priority: .userInitiated) {
            AlbumService.listUserAlbums()
        }.value
        // Bail if multi-select was toggled back off while we were fetching.
        guard isMultiSelectActive else { return }
        let nonContext = allAlbums.filter {
            !contextIDs.contains($0.id) && !pinnedIDs.contains($0.id)
        }
        for album in nonContext {
            extraAlbumIDs.insert(album.id)
        }
        extraAlbumInfos = nonContext
        recomputeMemberships()
    }

    func deactivateMultiSelect() async {
        guard beginWrite() else { return }
        defer { isWriting = false }
        let bulk = isBulkMode
        let ids = bulk ? Array(bulkSelectedIDs) : [currentAssetID].compactMap { $0 }
        let hasChanges = !multiSelectAdds.isEmpty || !multiSelectRemoves.isEmpty
        if !bulk && hasChanges && isSatisfied && !isSatisfiedByContextAlbum {
            showExtraOnlyAlert = true
            return
        }

        let edits = multiSelectAdds.map { AlbumEdit(albumID: $0, adding: true, photoIDs: ids) }
            + multiSelectRemoves.map { AlbumEdit(albumID: $0, adding: false, photoIDs: ids) }
        let result = await writeAlbums(ids.isEmpty ? [] : edits)
        let failedIDs = Set(result.failed.flatMap(\.photoIDs))
        if bulk {
            // Removing the current photo resets its selection and extra albums.
            // Preserve the destination picker when other photos need a retry.
            let extras = extraAlbumInfos
            finishBulkSort(applied: result.applied, failedIDs: failedIDs)
            if isBulkMode && !failedIDs.isEmpty {
                extraAlbumInfos = extras
                extraAlbumIDs = Set(extras.map(\.id))
            }
        }
        if bulk == isBulkMode {
            // Never transfer an old photo's pending edits to a new one.
            let retry = bulk || currentAssetID == ids.first ? result.failed : []
            multiSelectAdds = Set(retry.filter(\.adding).map(\.albumID))
            multiSelectRemoves = Set(retry.filter { !$0.adding }.map(\.albumID))
            isMultiSelectActive = !retry.isEmpty
            if !isMultiSelectActive {
                if !bulk, let id = currentAssetID {
                    extraAlbumIDs = extraAlbumIDs.filter { evaluator.members(of: $0).contains(id) }
                    refreshExtraAlbumInfos()
                } else {
                    extraAlbumIDs = []
                    extraAlbumInfos = []
                }
            }
        }
        recomputeMemberships()

        if !bulk, let id = ids.first, !result.applied.isEmpty {
            // A successful extra album mustn't hide a failed destination.
            // Leave incomplete work pending on this photo for the next Save.
            let satisfied = evaluator.isSatisfied(assetID: id, in: context)
            pushUndo(.albumEdits(result.applied, restoreIDs: satisfied ? [id] : []))
            if failedIDs.isEmpty && satisfied {
                Haptics.tap()
                finishSort(of: id)
            }
        }
    }

    func skipFromExtraOnlyAlert() async {
        showExtraOnlyAlert = false
        if saveLocalAction(.skip, bulk: false) {
            isMultiSelectActive = false
        }
    }

    func dismissExtraOnlyAlert() {
        showExtraOnlyAlert = false
    }

    // MARK: - Bulk sort mode

    func enterBulkMode() {
        if isMultiSelectActive {
            multiSelectAdds = []
            multiSelectRemoves = []
            isMultiSelectActive = false
            extraAlbumIDs = []
            extraAlbumInfos = []
        }
        isBulkMode = true
        bulkSelectedIDs = []
    }

    func exitBulkMode() {
        isBulkMode = false
        bulkSelectedIDs = []
        if isMultiSelectActive {
            multiSelectAdds = []
            multiSelectRemoves = []
            isMultiSelectActive = false
            extraAlbumIDs = []
            extraAlbumInfos = []
        }
        refreshCurrent()
    }

    func toggleBulkSelection(_ id: String) {
        if bulkSelectedIDs.contains(id) {
            bulkSelectedIDs.remove(id)
        } else {
            bulkSelectedIDs.insert(id)
        }
        Haptics.tap()
    }

    /// Replace the whole bulk selection — used by the grid's drag-select, which
    /// computes the swept range itself and provides its own per-cell haptics.
    func setBulkSelection(_ ids: Set<String>) {
        bulkSelectedIDs = ids
    }

    /// An album tap in bulk mode. With photos selected it sorts them straight to
    /// the album; with nothing selected yet it enters destination multi-select and
    /// pends the album, so you can pick destinations first, then the photos.
    func bulkAlbumTap(_ albumID: String) async {
        if !isMultiSelectActive && bulkSelectedIDs.isEmpty {
            await activateMultiSelect()
        }
        if isMultiSelectActive {
            await toggleAlbum(albumID)
        } else {
            await bulkSortToAlbum(albumID)
        }
    }

    func bulkSortToAlbum(_ albumID: String) async {
        guard !bulkSelectedIDs.isEmpty, beginWrite() else { return }
        defer { isWriting = false }
        let edit = AlbumEdit(albumID: albumID, adding: true, photoIDs: Array(bulkSelectedIDs))
        let result = await writeAlbums([edit])
        finishBulkSort(applied: result.applied, failedIDs: Set(result.failed.flatMap(\.photoIDs)))
    }

    private func finishBulkSort(applied: [AlbumEdit], failedIDs: Set<String>) {
        guard !applied.isEmpty else { return }
        let changed = Set(applied.flatMap(\.photoIDs))
        let satisfied = changed.filter { evaluator.isSatisfied(assetID: $0, in: context) }
        let completed = satisfied.subtracting(failedIDs)
        if !completed.isEmpty {
            withAnimation(queueAnimation) {
                queue.removeAll { completed.contains($0) }
            }
            if index >= queue.count { index = max(0, queue.count - 1) }
            bulkSelectedIDs.subtract(completed)
        }

        pushUndo(.albumEdits(applied, restoreIDs: satisfied))
        if failedIDs.isEmpty { Haptics.success() }
        refreshCurrent()
    }

    // MARK: - Bulk skip / delete / favorite

    func bulkSkip() async {
        saveLocalAction(.skip, bulk: true)
    }

    func bulkQueueDelete() async {
        saveLocalAction(.trash, bulk: true)
    }

    func bulkToggleFavorite() async {
        let selected = Array(bulkSelectedIDs)
        guard !selected.isEmpty, beginWrite() else { return }
        defer { isWriting = false }
        let assets = AlbumService.assets(for: selected)
        let shouldFavorite = assets.contains { !$0.isFavorite }
        var failures = selected.count - assets.count
        for asset in assets where asset.isFavorite != shouldFavorite {
            do {
                try await AlbumService.performFavorite(asset: asset, favorite: shouldFavorite)
            } catch {
                failures += 1
                Logger.app.error("Bulk favorite failed: \(error.localizedDescription)")
            }
        }
        reportWriteFailure(count: failures, noun: "favorite")
        if failures == 0 { Haptics.tap() }
        refreshCurrent()
    }

    /// Save any unrelated pending edits before staging this action so a
    /// rollback only affects the skip/trash rows owned by this operation.
    private func persistLocalChange(_ change: () -> Void) -> Bool {
        do {
            if modelContext.hasChanges { try modelContext.save() }
            change()
            do {
                try modelContext.save()
            } catch {
                modelContext.rollback()
                throw error
            }
            return true
        } catch {
            heroDepartedID = nil
            Haptics.warning()
            Logger.app.error("Local save failed: \(error.localizedDescription)")
            reportWriteFailure("Couldn't save this change on your device. Please try again.")
            return false
        }
    }

    private enum LocalAction { case skip, trash }

    @discardableResult
    private func saveLocalAction(_ action: LocalAction, bulk: Bool) -> Bool {
        let ids = bulk ? Array(bulkSelectedIDs) : [currentAsset?.localIdentifier].compactMap { $0 }
        guard !ids.isEmpty, beginWrite() else { return false }
        defer { isWriting = false }
        let saved = persistLocalChange {
            for id in ids {
                switch action {
                case .skip:
                    let skip = PhotoSkip(assetLocalID: id)
                    skip.context = context
                    modelContext.insert(skip)
                case .trash:
                    let pd = PendingDelete(assetLocalID: id)
                    pd.context = context
                    modelContext.insert(pd)
                }
            }
        }
        guard saved else { return false }
        switch action {
        case .skip:
            pushUndo(.skipped(localIDs: ids))
            Haptics.swipe()
        case .trash:
            pushUndo(.queuedDelete(localIDs: ids))
            Haptics.warning()
        }
        if bulk {
            let removedSet = Set(ids)
            withAnimation(queueAnimation) {
                queue.removeAll { removedSet.contains($0) }
            }
            if index >= queue.count { index = max(0, queue.count - 1) }
            bulkSelectedIDs.subtract(removedSet)
            refreshCurrent()
        } else {
            advance(removingCurrent: true)
        }
        return true
    }

    // MARK: - Advance / back

    /// Photo whose hero image departed on a flight to an album cell. Its
    /// carousel page hides the photo (the flight draws it) and fades the rest
    /// of the card, staying blank through its removal transition — so the
    /// photo never shows twice. Cleared wherever the photo stays current
    /// instead (no advance, failed write, undo).
    private(set) var heroDepartedID: String?

    /// Called when an album flight launches with the current photo, just
    /// before the album toggle that will advance past it.
    func noteHeroFlightDeparture(_ id: String?) {
        heroDepartedID = id
    }

    /// Advance past the current asset. When `removeCurrent` is true (used
    /// after satisfy / skip / delete) the item is removed in an animated
    /// transaction: its carousel page fades out in place while the next photo
    /// slides over to take its spot, and the thumbnail strip diffs the same
    /// way. Synchronous so callers' post-await state changes batch into one
    /// SwiftUI update instead of splitting across a suspension point.
    func advance(removingCurrent removeCurrent: Bool) {
        guard index < queue.count else { return }
        guard removeCurrent else {
            index = min(index + 1, queue.count - 1)
            refreshCurrent()
            return
        }
        let removedID = queue[index]
        withAnimation(reduceMotion ? nil : .interactiveSpring(duration: 0.25)) {
            queue.remove(at: index)
            // At the last position, fall back to the previous photo (or zero when empty).
            index = min(index, max(0, queue.count - 1))
            refreshCurrent()
        }
        // Keep the departed page blank while its removal transition runs, so
        // the photo can't flash back once the album flight lands.
        guard heroDepartedID == removedID else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard let self, self.heroDepartedID == removedID else { return }
            self.heroDepartedID = nil
        }
    }

    // MARK: - Skip

    func skip() async {
        saveLocalAction(.skip, bulk: false)
    }

    /// Insert `id` into the queue at the position that keeps the queue in the
    /// source pool's original order — so an undone item returns to where it was,
    /// not wherever the carousel happens to be scrolled. No-op if already present.
    private func insertInPoolOrder(_ id: String) {
        guard !queue.contains(id) else { return }
        let rank = poolRank[id] ?? Int.max
        let insertAt = queue.firstIndex { (poolRank[$0] ?? Int.max) > rank } ?? queue.count
        queue.insert(id, at: insertAt)
    }

    /// Bring an undone asset back as the current photo, restoring it to its
    /// original position in the queue.
    private func restoreToQueue(_ id: String) {
        if heroDepartedID == id { heroDepartedID = nil }
        insertInPoolOrder(id)
        if let i = queue.firstIndex(of: id) { index = i }
        refreshCurrent()
    }

    // MARK: - Delete (queue)

    func queueDelete() async {
        saveLocalAction(.trash, bulk: false)
    }

    // MARK: - Undo

    private func restoreAfterUndo(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        if ids.count == 1, let id = ids.first {
            restoreToQueue(id)
            return
        }
        withAnimation(queueAnimation) {
            for id in ids { insertInPoolOrder(id) }
        }
        if let first = queue.firstIndex(where: ids.contains) { index = first }
        refreshCurrent()
    }

    private func undoAlbumEdits(_ edits: [AlbumEdit], restoreIDs: Set<String>) async {
        let result = await writeAlbums(edits, undoing: true)
        let failedIDs = Set(result.failed.flatMap(\.photoIDs))
        if result.failed.isEmpty {
            undoStack.removeLast()
        } else if case .albumEdits = undoStack.last {
            undoStack[undoStack.count - 1] = .albumEdits(
                result.failed, restoreIDs: restoreIDs.intersection(failedIDs)
            )
        }

        // An incomplete sort may still be in the queue while awaiting retry.
        // Only reinsert a photo after all its inverses have succeeded and it
        // no longer belongs to another destination.
        let restored = restoreIDs.subtracting(failedIDs).filter {
            !queue.contains($0) && !evaluator.isSatisfied(assetID: $0, in: context)
        }
        restoreAfterUndo(restored)
        recomputeMemberships()
    }

    private func undoLocalChange<Row: PersistentModel>(
        _ ids: [String], rows: [Row], assetID: KeyPath<Row, String>
    ) {
        let selected = Set(ids)
        let matching = rows.filter { selected.contains($0[keyPath: assetID]) }
        let restored = Set(matching.map { $0[keyPath: assetID] })
        if !matching.isEmpty {
            let saved = persistLocalChange {
                for row in matching { modelContext.delete(row) }
            }
            guard saved else { return }
        }
        // The user may already have restored or deleted items in another view.
        undoStack.removeLast()
        if restored != selected {
            reportWriteFailure("Some photos were no longer in this list.")
        }
        restoreAfterUndo(restored)
    }

    func undo() async {
        guard let action = undoStack.last, beginWrite() else { return }
        defer { isWriting = false }
        switch action {
        case .sorted(let id, let albumID):
            let edit = AlbumEdit(albumID: albumID, adding: true, photoIDs: [id])
            await undoAlbumEdits([edit], restoreIDs: [id])
        case .albumEdits(let edits, let restoreIDs):
            await undoAlbumEdits(edits, restoreIDs: restoreIDs)
        case .skipped(let ids):
            undoLocalChange(ids, rows: context.skips, assetID: \.assetLocalID)
        case .queuedDelete(let ids):
            undoLocalChange(ids, rows: context.pendingDeletes, assetID: \.assetLocalID)
        }
    }

    // MARK: - PhotoKit change handling

    /// Called when the photo library reports a change via `changeTick`. During
    /// an active sort session the vast majority of these are self-write leaks
    /// (the `pendingSelfWrites` counter can't reliably suppress every PhotoKit
    /// callback). A full queue rebuild here would cost hundreds of milliseconds
    /// and stutter the UI, so we only refresh the current asset's metadata and
    /// schedule a coalesced album-count refresh. Actual queue rebuilds are
    /// deferred to explicit user actions: first load (`start`), view reappear
    /// (`refreshAfterReappear`), and context edit dismiss (`rebuildQueue`).
    func handleLibraryChange() {
        refreshCurrent()
        scheduleAlbumCountRefresh()
    }

    private var albumCountRefreshPending = false

    /// Coalesces bursts of change notifications — on large libraries (iCloud
    /// sync, launch indexing) PhotoKit can fire many per second, and doing a
    /// fetch per tick would hammer it. At most one refresh per window, with
    /// the PhotoKit work off the main actor.
    private func scheduleAlbumCountRefresh() {
        guard !albumCountRefreshPending else { return }
        albumCountRefreshPending = true
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self else { return }
            self.albumCountRefreshPending = false
            await self.refreshAlbumCountsNow()
        }
    }

    /// Re-reads counts for the cached album snapshots in place — order is
    /// preserved, so the frozen sort order is untouched. Cheap: one collection
    /// fetch (off-main) using estimated counts, no per-album asset
    /// enumeration. Covers changes that bypass the local count patching:
    /// external library edits and removals made in the album-contents sheet
    /// (whose self-writes don't bump `changeTick`, so the sheet's dismiss
    /// calls `refreshAlbumCounts()` directly).
    func refreshAlbumCounts() {
        Task { await refreshAlbumCountsNow() }
    }

    private func refreshAlbumCountsNow() async {
        let ids = (albumInfos + pinnedAlbumInfos + extraAlbumInfos).map(\.id)
        guard !ids.isEmpty else { return }
        let infos: [AlbumInfo] = await Task.detached(priority: .utility) {
            AlbumService.collections(for: ids).map { AlbumInfo(collection: $0) }
        }.value
        let byID = Dictionary(infos.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        albumInfos = albumInfos.map { byID[$0.id] ?? $0 }
        pinnedAlbumInfos = pinnedAlbumInfos.map { byID[$0.id] ?? $0 }
        extraAlbumInfos = extraAlbumInfos.map { byID[$0.id] ?? $0 }
    }

    /// Updates the default context's album IDs without counting assets per
    /// album. Used on the lightweight rebuild path where album counts are
    /// already maintained locally by `applyLocalMembershipChange`.
    private func refreshDefaultAlbumsLight() {
        let newIDs = AlbumService.listUserAlbumIDs()
        guard newIDs != context.albumLocalIDs else { return }
        context.albumLocalIDs = newIDs
        try? modelContext.save()
    }

    // MARK: - Reappear

    /// Lighter rebuild for when the view reappears after being off-screen.
    /// Re-fetches the source pool and refreshes album metadata but keeps the
    /// evaluator cache warm — avoids the N-album membership re-fetch that
    /// dominates a full `rebuildQueue()`.
    func refreshAfterReappear() async {
        if context.isDefault {
            refreshDefaultAlbumsLight()
        }

        let sourceKind = context.sourceKind
        let sourceAlbumLocalID = context.sourceAlbumLocalID
        let pool = await Task.detached(priority: .userInitiated) {
            AssetSource.queue(sourceKind: sourceKind, sourceAlbumLocalID: sourceAlbumLocalID)
        }.value

        await updateQueue(from: pool)

        refreshAlbumInfos()
        refreshExtraAlbumInfos()
        refreshCurrent()
    }
}
