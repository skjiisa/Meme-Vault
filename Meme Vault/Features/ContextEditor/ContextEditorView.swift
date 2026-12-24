//
//  ContextEditorView.swift
//  Meme Vault
//
//  Create or edit an OrgContext: name, source pool, and destination albums.
//

import SwiftUI
import SwiftData
import Photos

struct ContextEditorView: View {
    enum Mode {
        case create
        case edit(OrgContext)
    }

    let mode: Mode
    var onEditSaved: (UUID) -> Void = { _ in }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    // Working copies (so cancel really cancels in create mode)
    @State private var name: String = ""
    @State private var sourceKind: SourceKind = .allPhotos
    @State private var sourceAlbumLocalID: String?
    @State private var albumOrder: [String] = []
    @State private var pinnedAlbumOrder: [String] = []
    /// Subset of `albumOrder` whose albums start multi-select when tapped while
    /// sorting (instead of sorting immediately). Set per-row via the album menu.
    @State private var multiSelectIDs: Set<String> = []
    @State private var autoSortByCount: Bool = false

    @State private var saveFailed = false
    @State private var showingSourcePicker = false
    @State private var showingAlbumPicker = false
    @State private var showingPinnedPicker = false
    @State private var lastAutoName: String = ""

    /// Whether the context being edited is the default context.
    private var isDefaultContext: Bool {
        if case .edit(let ctx) = mode { return ctx.isDefault }
        return false
    }

    var body: some View {
        NavigationStack {
            Form {
                if isDefaultContext {
                    defaultContextSections
                } else {
                    editableSections
                }
            }
            .onChange(of: sourceAlbumLocalID) { _, newValue in
                guard case .create = mode, sourceKind == .album else { return }
                if let id = newValue,
                   let title = AlbumService.collection(for: id)?.localizedTitle {
                    if name.isEmpty || name == lastAutoName {
                        name = title
                        lastAutoName = title
                    }
                }
            }
            .navigationTitle(navTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") {
                        if case .create = mode {
                            // Draft context was not yet created — nothing to delete.
                        }
                        dismiss()
                    }
                }
                if !isDefaultContext {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Save") { save() }
                            .disabled(!isValid)
                    }
                }
            }
            .sheet(isPresented: $showingSourcePicker) {
                AlbumPicker(
                    title: "Source Album",
                    mode: .single(Binding(
                        get: { sourceAlbumLocalID },
                        set: { sourceAlbumLocalID = $0 }
                    ))
                )
            }
            .sheet(isPresented: $showingAlbumPicker) {
                AlbumPicker(
                    title: "Destination Albums",
                    mode: .multi(albumSelectionBinding),
                    excludeIDs: Set(pinnedAlbumOrder)
                )
            }
            .sheet(isPresented: $showingPinnedPicker) {
                AlbumPicker(
                    title: "Pinned Albums",
                    mode: .multi(pinnedSelectionBinding),
                    excludeIDs: Set(albumOrder)
                )
            }
            .alert("Couldn’t Save Context", isPresented: $saveFailed) {
                Button("OK", role: .cancel) { }
            } message: {
                Text("Check that your device has free storage, then try again.")
            }
            .onAppear(perform: setup)
        }
    }

    // MARK: - Default context (read-only)

    @ViewBuilder
    private var defaultContextSections: some View {
        Section("Name") {
            Text("Unsorted")
                .foregroundStyle(.secondary)
        }
        Section("Source") {
            Label("All Photos", systemImage: "photo.on.rectangle.angled")
                .foregroundStyle(.secondary)
        }
        Section {
            if case .edit(let context) = mode {
                Toggle("Sort by Album Size", isOn: Binding(
                    get: { context.autoSortAlbumsByCount },
                    set: { value in
                        do {
                            try modelContext.saveChanges { context.autoSortAlbumsByCount = value }
                            onEditSaved(context.uuid)
                        } catch {
                            saveFailed = true
                        }
                    }
                ))
            }
            Label("All albums in your library", systemImage: "rectangle.stack")
                .foregroundStyle(.secondary)
        } header: {
            Text("Destination Albums")
        } footer: {
            Text("This context automatically includes all albums and updates when albums are created or deleted.")
        }
    }

    // MARK: - Editable sections

    @ViewBuilder
    private var editableSections: some View {
        Section("Source") {
            Picker("Photos to sort", selection: $sourceKind) {
                Text("All Photos").tag(SourceKind.allPhotos)
                Text("Specific Album").tag(SourceKind.album)
            }
            if sourceKind == .album {
                Button {
                    showingSourcePicker = true
                } label: {
                    HStack {
                        Text(sourceAlbumName)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        Section("Name") {
            TextField("Context name", text: $name)
        }
        Section {
            Toggle("Sort by Album Size", isOn: $autoSortByCount)
        } header: {
            Text("Destination Albums")
        }
        Section {
            if !albumOrder.isEmpty {
                ForEach(selectedAlbumInfos, id: \.id) { info in
                    destinationRow(info)
                }
                .onDelete { offsets in
                    let infos = selectedAlbumInfos
                    for index in offsets { removeAlbum(infos[index].id) }
                }
                .onMove { from, to in
                    albumOrder.move(fromOffsets: from, toOffset: to)
                }
                .moveDisabled(autoSortByCount)
                .deleteDisabled(autoSortByCount)
            }
            Button {
                showingAlbumPicker = true
            } label: {
                Label("Choose Albums", systemImage: "plus")
            }
        } footer: {
            Text(autoSortByCount
                 ? "Albums are sorted by item count, most first. Tap an album to set how tapping it behaves while sorting."
                 : "Tap an album to set how tapping it behaves while sorting. Hold and drag to reorder; swipe to remove.")
        }
        Section {
            if !pinnedAlbumOrder.isEmpty {
                ForEach(pinnedAlbumInfos, id: \.id) { info in
                    HStack {
                        Image(systemName: "pin")
                            .foregroundStyle(.secondary)
                        Text(info.title)
                        Spacer()
                        Text("^[\(info.assetCount) photo](inflect: true)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .onDelete { offsets in
                    let infos = pinnedAlbumInfos
                    for index in offsets {
                        pinnedAlbumOrder.removeAll { $0 == infos[index].id }
                    }
                }
            }
            Button {
                showingPinnedPicker = true
            } label: {
                Label("Choose Albums", systemImage: "plus")
            }
        } header: {
            Text("Pinned Albums")
        } footer: {
            Text("Pinned albums always appear during sorting with a faded look. Tapping one enters multi-select mode.")
        }
    }

    // MARK: - Destination rows

    /// A destination album row. The whole row is a menu: tapping it lets the user
    /// choose how the album behaves when tapped during sorting (sort immediately
    /// vs. start multi-select), or remove it.
    @ViewBuilder
    private func destinationRow(_ info: AlbumInfo) -> some View {
        let isMulti = multiSelectIDs.contains(info.id)
        Menu {
            Picker("Tap Behavior", selection: multiSelectBinding(info.id)) {
                Label("Sort on Tap", systemImage: "hand.tap").tag(false)
                Label("Multi-Select on Tap", systemImage: "rectangle.stack.badge.plus").tag(true)
            }
            Button(role: .destructive) {
                removeAlbum(info.id)
            } label: {
                Label("Remove from Destinations", systemImage: "trash")
            }
        } label: {
            HStack(spacing: 8) {
                if !autoSortByCount {
                    Image(systemName: "line.3.horizontal")
                        .foregroundStyle(Color(.tertiaryLabel))
                        .font(.subheadline)
                }
                Image(systemName: isMulti ? "rectangle.stack.badge.plus" : "rectangle.stack")
                    .foregroundStyle(isMulti ? Color.accentColor : Color.secondary)
                Text(info.title)
                    .foregroundStyle(Color.primary)
                Spacer()
                if isMulti {
                    Text("Multi-Select")
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                } else if autoSortByCount {
                    Text("^[\(info.assetCount) photo](inflect: true)")
                        .font(.caption)
                        .foregroundStyle(Color.secondary)
                }
                Image(systemName: "ellipsis.circle")
                    .foregroundStyle(Color(.tertiaryLabel))
            }
            .contentShape(Rectangle())
        }
        // Render the menu's label as plain content so it doesn't inherit the
        // accent (blue) button tint across the whole row.
        .buttonStyle(.plain)
    }

    private func multiSelectBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { multiSelectIDs.contains(id) },
            set: { isOn in
                if isOn { multiSelectIDs.insert(id) } else { multiSelectIDs.remove(id) }
            }
        )
    }

    private func removeAlbum(_ id: String) {
        albumOrder.removeAll { $0 == id }
        multiSelectIDs.remove(id)
    }

    // MARK: - Setup

    private func setup() {
        switch mode {
        case .create:
            break
        case .edit(let ctx):
            name = ctx.name
            sourceKind = ctx.sourceKind
            sourceAlbumLocalID = ctx.sourceAlbumLocalID
            albumOrder = ctx.albumLocalIDs
            pinnedAlbumOrder = ctx.pinnedAlbumLocalIDs
            multiSelectIDs = Set(ctx.multiSelectAlbumLocalIDs)
            autoSortByCount = ctx.autoSortAlbumsByCount
        }
    }

    private var navTitle: String {
        if isDefaultContext { return "Default Context" }
        switch mode {
        case .create: return "New Context"
        case .edit:   return "Edit Context"
        }
    }

    private var sourceAlbumName: String {
        guard let id = sourceAlbumLocalID,
              let title = AlbumService.collection(for: id)?.localizedTitle
        else { return "Choose an Album…" }
        return title
    }

    private var isValid: Bool {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        if sourceKind == .album && sourceAlbumLocalID == nil { return false }
        return !albumOrder.isEmpty
    }

    private var albumSelectionBinding: Binding<Set<String>> {
        Binding(
            get: { Set(albumOrder) },
            set: { newSet in
                albumOrder.removeAll { !newSet.contains($0) }
                for id in newSet where !albumOrder.contains(id) {
                    albumOrder.append(id)
                }
            }
        )
    }

    private var pinnedSelectionBinding: Binding<Set<String>> {
        Binding(
            get: { Set(pinnedAlbumOrder) },
            set: { newSet in
                pinnedAlbumOrder.removeAll { !newSet.contains($0) }
                for id in newSet where !pinnedAlbumOrder.contains(id) {
                    pinnedAlbumOrder.append(id)
                }
            }
        )
    }

    private var pinnedAlbumInfos: [AlbumInfo] {
        let collections = AlbumService.collections(for: pinnedAlbumOrder)
        let byID = Dictionary(uniqueKeysWithValues: collections.map {
            ($0.localIdentifier, AlbumInfo(collection: $0))
        })
        return pinnedAlbumOrder.compactMap { byID[$0] }
    }

    private var selectedAlbumInfos: [AlbumInfo] {
        let collections = AlbumService.collections(for: albumOrder)
        let byID = Dictionary(uniqueKeysWithValues: collections.map {
            ($0.localIdentifier, AlbumInfo(collection: $0))
        })
        var infos = albumOrder.compactMap { byID[$0] }
        if autoSortByCount {
            infos.sort { $0.assetCount > $1.assetCount }
        }
        return infos
    }

    // MARK: - Save

    private func save() {
        let orderedIDs: [String]
        if autoSortByCount {
            orderedIDs = selectedAlbumInfos.map(\.id)
        } else {
            orderedIDs = albumOrder
        }

        do {
            try modelContext.saveChanges {
                let context: OrgContext
                switch mode {
                case .create:
                    context = OrgContext(name: name.trimmingCharacters(in: .whitespaces))
                    modelContext.insert(context)
                case .edit(let existing):
                    context = existing
                    context.name = name.trimmingCharacters(in: .whitespaces)
                }
                context.sourceKind = sourceKind
                context.sourceAlbumLocalID = sourceKind == .album ? sourceAlbumLocalID : nil
                context.albumLocalIDs = orderedIDs
                context.pinnedAlbumLocalIDs = pinnedAlbumOrder
                context.multiSelectAlbumLocalIDs = orderedIDs.filter { multiSelectIDs.contains($0) }
                context.autoSortAlbumsByCount = autoSortByCount
            }
            if case .edit(let context) = mode { onEditSaved(context.uuid) }
            dismiss()
        } catch {
            // Keep the draft in @State so the user can retry without retyping.
            saveFailed = true
        }
    }
}
