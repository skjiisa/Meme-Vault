//
//  PhotoCollectionView.swift
//  Meme Vault
//
//  Shared grid view for browsing a photo collection. Three modes:
//  trashed photos, skipped photos (both SwiftData-backed), and the contents
//  of a Photos album (loaded asynchronously from the Photos library).
//  Supports tap-to-restore with confirmation, context-menu actions, and
//  animated removal.
//

import SwiftUI
import SwiftData
import Photos

struct AlbumSheetItem: Identifiable {
    let id: String
    let title: String
}

struct PhotoCollectionView: View {
    enum Mode: Identifiable {
        case trash
        case skipped(OrgContext)
        case album(AlbumSheetItem)

        var id: String {
            switch self {
            case .trash: "trash"
            case .skipped(let ctx): "skipped-\(ctx.uuid.uuidString)"
            case .album(let item): "album-\(item.id)"
            }
        }

        var isTrash: Bool {
            if case .trash = self { true } else { false }
        }

        var isAlbum: Bool {
            if case .album = self { true } else { false }
        }
    }

    let mode: Mode
    let onRestore: (UUID) -> Void
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \PendingDelete.queuedAt, order: .reverse)
    private var pendingDeletes: [PendingDelete]

    @Query(sort: \PhotoSkip.skippedAt, order: .reverse)
    private var skips: [PhotoSkip]

    /// Asset IDs for `.album` mode, loaded off-main in `loadAlbumAssets()`.
    /// Unused by the SwiftData-backed modes.
    @State private var albumAssetIDs: [String] = []

    @State private var showRestoreAlert = false
    @State private var restoreAssetID: String?
    @State private var showRemoveAlert = false
    @State private var removeAssetID: String?
    @State private var isDeleting = false
    @State private var cleanupIDs: Set<PersistentIdentifier> = []
    @State private var saveFailed = false
    @State private var showError = false
    @State private var errorMessage: String?

    init(mode: Mode, onRestore: @escaping (UUID) -> Void = { _ in }) {
        self.mode = mode
        self.onRestore = onRestore
        if case .skipped(let context) = mode {
            let contextID = context.persistentModelID
            _skips = Query(
                filter: #Predicate { $0.context?.persistentModelID == contextID },
                sort: \PhotoSkip.skippedAt,
                order: .reverse
            )
        }
    }

    // MARK: - Derived state

    private var assetIDs: [String] {
        switch mode {
        case .trash: pendingDeletes.map(\.assetLocalID)
        case .skipped: skips.map(\.assetLocalID)
        case .album: albumAssetIDs
        }
    }

    private var fetchFailed: Bool {
        switch mode {
        case .trash: _pendingDeletes.fetchError != nil
        case .skipped: _skips.fetchError != nil
        case .album: false
        }
    }

    private var navigationTitle: String {
        switch mode {
        case .trash: "Trash"
        case .skipped(let ctx): "\(ctx.name) - Skipped"
        case .album(let item): item.title
        }
    }

    private var emptyTitle: String {
        switch mode {
        case .trash: "Trash is Empty"
        case .skipped: "No Skipped Photos"
        case .album: "Empty Album"
        }
    }

    private var emptyIcon: String {
        switch mode {
        case .trash: "trash.slash"
        case .skipped: "checkmark"
        case .album: "photo.on.rectangle"
        }
    }

    private var emptyDescription: String {
        switch mode {
        case .trash: "Photos you queue for deletion will appear here."
        case .skipped: "Photos you skip in the sort queue will appear here."
        case .album: "This album has no photos."
        }
    }

    private var restoreLabel: String {
        mode.isTrash ? "Restore" : "Unskip"
    }

    // MARK: - Body

    var body: some View {
        // All modes are presented as sheets, so each provides its own
        // navigation chrome.
        NavigationStack { content }
    }

    @ViewBuilder
    private var content: some View {
        Group {
            if fetchFailed {
                ContentUnavailableView("Can’t Load Photos", systemImage: "exclamationmark.triangle",
                                       description: Text("Check device storage and reopen this list to try again."))
            } else if assetIDs.isEmpty {
                ContentUnavailableView(
                    emptyTitle,
                    systemImage: emptyIcon,
                    description: Text(emptyDescription)
                )
            } else {
                grid
                    .disabled(isDeleting || saveFailed || !cleanupIDs.isEmpty)
            }
        }
        .safeAreaInset(edge: .top) {
            // A restore can fail while its confirmation alert is dismissing.
            // Keep the storage error visible without presenting a second alert.
            if saveFailed || !cleanupIDs.isEmpty {
                VStack(spacing: 8) {
                    if saveFailed {
                        Text("Camera Collie couldn’t save this change. Check device storage and try again.")
                        Button("Dismiss") { saveFailed = false }
                    } else {
                        Text("The deletion succeeded in Photos, but Camera Collie couldn’t update Trash. Check device storage and retry to update just the list.")
                        Button("Retry Updating Trash") { finishCleanup(cleanupIDs) }
                    }
                }
                .font(.callout)
                .buttonStyle(.bordered)
                .padding()
                .frame(maxWidth: .infinity)
                .background(.regularMaterial)
            }
        }
        .interactiveDismissDisabled(isDeleting)
        .navigationTitle(navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Done", action: dismiss.callAsFunction)
                    .disabled(isDeleting)
            }
            if mode.isTrash, !fetchFailed, !pendingDeletes.isEmpty, cleanupIDs.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    Button(role: .destructive) {
                        Task { await permanentlyDelete(pendingDeletes) }
                    } label: {
                        if isDeleting { ProgressView() }
                        else { Text("Empty Trash") }
                    }
                    .disabled(isDeleting || saveFailed)
                }
            }
        }
        .task {
            if mode.isAlbum { await loadAlbumAssets() }
        }
        .alert(
            mode.isTrash ? "Restore Photo?" : "Unskip Photo?",
            isPresented: $showRestoreAlert
        ) {
            Button(restoreLabel) {
                if let id = restoreAssetID {
                    restore(assetID: id)
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text(mode.isTrash
                 ? "This photo will be removed from the trash."
                 : "This photo will return to the sort queue.")
        }
        .alert("Remove from Album?", isPresented: $showRemoveAlert) {
            Button("Remove", role: .destructive) {
                if let id = removeAssetID {
                    Task { await removeFromAlbum(assetID: id) }
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This photo will be removed from \"\(navigationTitle)\". It won't be deleted from your library.")
        }
        .alert("Couldn’t Complete Action", isPresented: $showError) { } message: {
            Text(errorMessage ?? "")
        }
    }

    private var grid: some View {
        PhotoGrid(assetIDs: assetIDs) { assetID in
            Button {
                primaryTap(assetID: assetID)
            } label: {
                ThumbnailCell(assetLocalID: assetID, showRestoreIndicator: mode.isTrash)
            }
            .buttonStyle(.plain)
            .contextMenu { menuItems(for: assetID) }
        }
    }

    /// The default tap action: remove-from-album for albums, restore for
    /// trash/skipped. Both surface a confirmation alert.
    private func primaryTap(assetID: String) {
        if mode.isAlbum {
            removeAssetID = assetID
            showRemoveAlert = true
        } else {
            restoreAssetID = assetID
            showRestoreAlert = true
        }
    }

    @ViewBuilder
    private func menuItems(for assetID: String) -> some View {
        if mode.isAlbum {
            Button("Remove from Album", systemImage: "minus.circle", role: .destructive) {
                removeAssetID = assetID
                showRemoveAlert = true
            }
            Button("Delete", systemImage: "trash", role: .destructive) {
                Task { await deletePhoto(assetID: assetID) }
            }
        } else {
            Button(restoreLabel, systemImage: "arrow.uturn.backward") {
                restore(assetID: assetID)
            }
            Button("Delete", systemImage: "trash", role: .destructive) {
                deleteItem(assetID: assetID)
            }
        }
    }

    // MARK: - Actions

    private func restore(assetID: String) {
        do {
            switch mode {
            case .trash:
                if let entry = pendingDeletes.first(where: { $0.assetLocalID == assetID }) {
                    let contextID = entry.context?.uuid
                    try modelContext.saveChanges { modelContext.delete(entry) }
                    if let contextID { onRestore(contextID) }
                }
            case .skipped(let context):
                if let skip = skips.first(where: { $0.assetLocalID == assetID }) {
                    try modelContext.saveChanges { modelContext.delete(skip) }
                    onRestore(context.uuid)
                }
            case .album:
                break
            }
        } catch {
            saveFailed = true
        }
    }

    private func deleteItem(assetID: String) {
        switch mode {
        case .trash:
            let entries = pendingDeletes.filter { $0.assetLocalID == assetID }
            Task { await permanentlyDelete(entries) }
        case .skipped:
            guard let skip = skips.first(where: { $0.assetLocalID == assetID }) else { return }
            do {
                try modelContext.moveToTrash(skip)
            } catch {
                saveFailed = true
            }
        case .album:
            break
        }
    }

    private func permanentlyDelete(_ entries: [PendingDelete]) async {
        guard !isDeleting, cleanupIDs.isEmpty, !entries.isEmpty else { return }
        isDeleting = true
        defer { isDeleting = false }

        // Save any outstanding work before requesting irreversible changes.
        do {
            if modelContext.hasChanges { try modelContext.save() }
        } catch {
            saveFailed = true
            return
        }
        let ids = Set(entries.map(\.persistentModelID))
        let assets = AlbumService.assets(for: entries.map(\.assetLocalID))
        // A change in access can make existing assets look missing.
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else {
            errorMessage = "Allow full photo access in Settings, then try again."
            showError = true
            return
        }
        if assets.isEmpty {
            do {
                try modelContext.clearTrashEntries(ids)
            } catch {
                saveFailed = true
            }
            return
        }

        do {
            try await AlbumService.deleteAssets(assets)
        } catch {
            if (error as NSError).code == 3072 { return }
            errorMessage = error.localizedDescription
            showError = true
            return
        }
        finishCleanup(ids)
    }

    private func finishCleanup(_ ids: Set<PersistentIdentifier>) {
        do {
            try modelContext.clearTrashEntries(ids)
            cleanupIDs = []
            Haptics.success()
        } catch {
            // The Photos change is final. Retrying must only touch SwiftData.
            cleanupIDs = ids
        }
    }

    private func loadAlbumAssets() async {
        guard case .album(let item) = mode else { return }
        // Enumerating a large album synchronously on the main actor freezes the
        // sheet on open (≈100–200 ms on a big library), so do it off-main and
        // hand back the plain (Sendable) IDs.
        let albumID = item.id
        let ids = await Task.detached(priority: .userInitiated) { () -> [String] in
            guard let collection = AlbumService.collection(for: albumID) else { return [] }
            let opts = PHFetchOptions()
            opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            let result = PHAsset.fetchAssets(in: collection, options: opts)
            var ids: [String] = []
            ids.reserveCapacity(result.count)
            result.enumerateObjects { asset, _, _ in
                ids.append(asset.localIdentifier)
            }
            return ids
        }.value
        albumAssetIDs = ids
    }

    /// Permanently delete an album photo from the Photos library. The OS
    /// presents its own delete confirmation, so no custom alert is needed
    /// (matching the trash/skipped delete path).
    private func deletePhoto(assetID: String) async {
        let assets = AlbumService.assets(for: [assetID])
        guard !assets.isEmpty else {
            withAnimation { albumAssetIDs.removeAll { $0 == assetID } }
            return
        }
        do {
            try await AlbumService.deleteAssets(assets)
            withAnimation { albumAssetIDs.removeAll { $0 == assetID } }
        } catch {
            let nsErr = error as NSError
            if nsErr.code == 3072 { return }  // user cancelled the system delete dialog
            errorMessage = error.localizedDescription
            showError = true
        }
    }

    private func removeFromAlbum(assetID: String) async {
        guard case .album(let item) = mode,
              let asset = AlbumService.asset(for: assetID),
              let collection = AlbumService.collection(for: item.id) else { return }
        do {
            try await AlbumService.remove(asset, from: collection)
            withAnimation {
                albumAssetIDs.removeAll { $0 == assetID }
            }
        } catch {
            errorMessage = error.localizedDescription
            showError = true
        }
    }
}
