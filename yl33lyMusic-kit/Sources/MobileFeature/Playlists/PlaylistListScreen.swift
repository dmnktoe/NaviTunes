#if os(iOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct PlaylistListScreen: View {
    nonisolated enum Layout: String, CaseIterable, Identifiable, Sendable {
        case grid, list

        var id: String { rawValue }

        var title: String {
            switch self {
            case .grid: String(localized: "Grid")
            case .list: String(localized: "List")
            }
        }

        var systemImage: String {
            switch self {
            case .grid: "square.grid.2x2"
            case .list: "list.bullet"
            }
        }
    }

    let session: AppModel.Session
    let smartLists: SmartLists

    @Environment(Navigator.self) private var navigator: Navigator?
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @AppStorage(SettingsKey.mobilePlaylistLayout) private var storedLayout = Layout.grid.rawValue
    @AppStorage(SettingsKey.mobileAlbumColumns) private var compactColumns = GridColumns.automatic
    @AppStorage(SettingsKey.mobileAlbumColumnsRegular) private var regularColumns = GridColumns.automatic
    @State private var newName = ""
    @State private var renamingID: String?
    @State private var deleting: PlaylistsModel.Summary?

    private struct GridLine: Identifiable {
        var items: [PlaylistsModel.Summary]

        var id: String { items.first?.id ?? "" }
    }

    private var playlists: PlaylistsModel { session.playlists }
    private var layout: Layout { Layout(rawValue: storedLayout) ?? .grid }
    private var columnCount: Int {
        let isWide = sizeClass == .regular || verticalSizeClass == .compact
        let chosen = sizeClass == .regular ? regularColumns : compactColumns
        if chosen > GridColumns.automatic { return chosen }
        return isWide ? 4 : 2
    }

    var body: some View {
        List {
            Section {
                if playlists.all.isEmpty {
                    emptyState
                } else {
                    switch layout {
                    case .grid: grid
                    case .list: rows
                    }
                }
            }
            .listSectionSeparator(.hidden, edges: .top)
            Section {
                smartHeader
                smartGrid
            }
            .listSectionSeparator(.hidden)
        }
        .listStyle(.plain)
        .environment(\.defaultMinListRowHeight, 0)
        .navigationTitle("Playlists")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !playlists.all.isEmpty {
                    Menu("View", systemImage: layout.systemImage) {
                        Picker("View", selection: $storedLayout) {
                            ForEach(Layout.allCases) { layout in
                                Label(layout.title, systemImage: layout.systemImage).tag(layout.rawValue)
                            }
                        }
                    }
                }
                Button("New Playlist", systemImage: "plus") { playlists.create() }
            }
        }
        .onChange(of: playlists.renaming) { _, id in
            guard let id else { return }
            playlists.renaming = nil
            newName = playlists.all.first { $0.id == id }?.name ?? PlaylistsModel.untitled
            renamingID = id
        }
        .alert(
            "Playlist Name",
            isPresented: Binding(get: { renamingID != nil }, set: { if !$0 { renamingID = nil } })
        ) {
            TextField("Name", text: $newName)
            Button("Save") {
                if let renamingID { playlists.rename(renamingID, to: newName) }
                renamingID = nil
            }
            Button("Cancel", role: .cancel) { renamingID = nil }
        }
        .confirmationDialog(
            "Delete “\(deleting?.name ?? "")”?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete Playlist", role: .destructive) {
                if let deleting { playlists.delete(deleting.id) }
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: {
            Text("The playlist is also removed from the server. Its songs stay in your library.")
        }
    }

    // MARK: Playlists

    private var grid: some View {
        ForEach(gridLines) { line in
            LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 0) {
                ForEach(line.items) { playlist in
                    card(playlist)
                }
            }
            .listRowInsets(EdgeInsets(top: Spacing.s, leading: Self.margin, bottom: Spacing.m, trailing: Self.margin))
            .listRowSeparator(.hidden)
        }
    }

    private var gridLines: [GridLine] {
        let all = playlists.all
        return stride(from: 0, to: all.count, by: columnCount).map { start in
            GridLine(items: Array(all[start..<min(start + columnCount, all.count)]))
        }
    }

    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Spacing.l, alignment: .top), count: columnCount)
    }

    private func card(_ playlist: PlaylistsModel.Summary) -> some View {
        let ids = playlists.tracks(of: playlist.id)
        let playback = session.playback
        let isCurrent = playback.track != nil && playback.queue.sourceOrder.map(\.trackID) == ids
        return PlaylistGridCard(
            name: playlist.name,
            detail: songCount(ids.count),
            coverIDs: coverIDs(of: ids),
            isReadOnly: playlist.isReadOnly,
            isKept: session.downloads.isKept(playlist: playlist.id),
            covers: session.covers,
            open: { navigator?.show(.playlist(playlist.id)) },
            isPlaying: isCurrent && playback.isPlaying,
            play: ids.isEmpty ? nil : {
                if isCurrent {
                    playback.togglePlayPause()
                } else {
                    playback.playInOrder(ids)
                }
            }
        )
        .contextMenu { actions(for: playlist) }
    }

    private var rows: some View {
        ForEach(playlists.all) { playlist in
            NavigationLink(value: MobileRoute.playlist(playlist.id)) {
                PlaylistListRow(
                    name: playlist.name,
                    detail: songCount(playlists.tracks(of: playlist.id).count),
                    coverIDs: coverIDs(of: playlists.tracks(of: playlist.id)),
                    isReadOnly: playlist.isReadOnly,
                    isKept: session.downloads.isKept(playlist: playlist.id),
                    covers: session.covers
                )
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if !playlist.isReadOnly {
                    Button("Delete", systemImage: "trash") { deleting = playlist }
                        .tint(.red)
                    Button("Rename", systemImage: "pencil") { beginRenaming(playlist) }
                }
            }
            .contextMenu { actions(for: playlist) }
        }
    }

    @ViewBuilder
    private func actions(for playlist: PlaylistsModel.Summary) -> some View {
        let ids = playlists.tracks(of: playlist.id)
        Button("Play", systemImage: "play") { session.playback.playInOrder(ids) }
        Button("Shuffle", systemImage: "shuffle") { session.playback.playShuffled(ids) }
        Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
            session.playback.playNext(ids)
        }
        Button("Play Last", systemImage: "text.line.last.and.arrowtriangle.forward") {
            session.playback.enqueue(ids)
        }
        if !playlist.isReadOnly {
            Divider()
            Button("Rename", systemImage: "pencil") { beginRenaming(playlist) }
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = playlist }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Playlists", systemImage: "music.note.list")
        } description: {
            Text("Tap the plus button to create one.")
        } actions: {
            Button("New Playlist", systemImage: "plus") { playlists.create() }
                .buttonStyle(.glassProminent)
        }
        .listRowSeparator(.hidden)
    }

    // MARK: Smart Playlists

    private var smartHeader: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Smart Playlists")
                .font(.title2.weight(.semibold))
                .tracking(-0.4)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Spacing.m)
            Button("New Smart Playlist", systemImage: "plus") { session.smartPlaylists.createNew() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .font(.title3.weight(.medium))
        }
        .listRowInsets(EdgeInsets(top: Spacing.xxl, leading: Self.margin, bottom: Spacing.m, trailing: Self.margin))
        .listRowSeparator(.hidden)
    }

    private var smartGrid: some View {
        LazyVGrid(columns: gridColumns, alignment: .leading, spacing: Spacing.l) {
            ForEach(SmartList.allCases.filter { $0 != .favorites }) { list in
                Button {
                    navigator?.show(.smartList(list))
                } label: {
                    SmartPlaylistCard(
                        title: list.title, detail: songCount(smartLists.count(list)), systemImage: list.systemImage
                    )
                }
                .buttonStyle(PressStyle())
            }
            ForEach(session.smartPlaylists.definitions) { playlist in
                Button {
                    navigator?.show(.smartPlaylist(playlist.id))
                } label: {
                    SmartPlaylistCard(
                        title: playlist.name, detail: songCount(session.smartPlaylists.count(playlist.id)),
                        systemImage: SmartPlaylists.systemImage
                    )
                }
                .buttonStyle(PressStyle())
                .contextMenu {
                    Button("Edit", systemImage: "slider.horizontal.3") { session.smartPlaylists.edit(playlist.id) }
                    Button("Duplicate", systemImage: "plus.square.on.square") { _ = session.smartPlaylists.duplicate(playlist.id) }
                    Button("Delete", systemImage: "trash", role: .destructive) { session.smartPlaylists.confirmingDeletion = playlist }
                }
            }
        }
        .listRowInsets(EdgeInsets(top: 0, leading: Self.margin, bottom: Spacing.xxl, trailing: Self.margin))
        .listRowSeparator(.hidden)
    }

    private func coverIDs(of trackIDs: [String]) -> [String] {
        PlaylistArtwork.coverIDs(of: session.content.rows(for: trackIDs))
    }

    private func songCount(_ count: Int) -> String {
        Formats.count(count, one: String(localized: "song"), many: String(localized: "songs"))
    }

    private func beginRenaming(_ playlist: PlaylistsModel.Summary) {
        newName = playlist.name
        renamingID = playlist.id
    }

    private static let margin: CGFloat = Spacing.l
}

// MARK: - Rows and Cards

private struct PlaylistGridCard: View {
    let name: String
    let detail: String
    let coverIDs: [String]
    let isReadOnly: Bool
    let isKept: Bool
    let covers: CoverArtCache
    let open: () -> Void
    let isPlaying: Bool
    let play: (() -> Void)?

    @Environment(\.showsTileTitles) private var showsTitles

    var body: some View {
        Button(action: open) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                PlaylistArtwork(coverIDs: coverIDs, covers: covers)
                    .clipShape(.rect(cornerRadius: PlaylistMetric.cardRadius, style: .continuous))
                    .elevation(.tile)
                if showsTitles {
                    PlaylistCaption(name: name, detail: detail, isReadOnly: isReadOnly, isKept: isKept)
                        .font(.subheadline.weight(.semibold))
                }
            }
            .contentShape(.rect)
        }
        .accessibilityLabel(Text(verbatim: "\(name), \(detail)"), isEnabled: !showsTitles)
        .buttonStyle(PressStyle())
        .overlay(alignment: .top) {
            if let play {
                Color.clear
                    .allowsHitTesting(false)
                    .aspectRatio(1, contentMode: .fit)
                    .overlay(alignment: .bottomTrailing) { playButton(play) }
            }
        }
    }

    private func playButton(_ play: @escaping () -> Void) -> some View {
        Button(action: play) {
            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                .font(.footnote.weight(.bold))
                .foregroundStyle(.white)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: PlaylistMetric.playButton, height: PlaylistMetric.playButton)
                .glassEffect(.regular.tint(.accentColor), in: .circle)
                .padding(Spacing.s)
                .contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(isPlaying ? Text("Pause") : Text("Play \(name)"))
    }
}

private struct PlaylistListRow: View {
    let name: String
    let detail: String
    let coverIDs: [String]
    let isReadOnly: Bool
    let isKept: Bool
    let covers: CoverArtCache

    var body: some View {
        HStack(spacing: Spacing.m) {
            PlaylistArtwork(coverIDs: coverIDs, covers: covers, isThumbnail: true)
                .frame(width: PlaylistMetric.rowArtwork, height: PlaylistMetric.rowArtwork)
                .clipShape(.rect(cornerRadius: PlaylistMetric.rowRadius, style: .continuous))
                .elevation(.tile)
            PlaylistCaption(name: name, detail: detail, isReadOnly: isReadOnly, isKept: isKept)
        }
        .padding(.vertical, Spacing.xxs)
    }
}

private struct PlaylistCaption: View {
    let name: String
    let detail: String
    let isReadOnly: Bool
    let isKept: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(name)
                .foregroundStyle(.primary)
            HStack(spacing: Spacing.xs) {
                if isKept {
                    Image(systemName: "arrow.down.circle.fill")
                        .accessibilityLabel(Text("Downloaded"))
                }
                if isReadOnly {
                    Image(systemName: "gearshape.fill")
                        .accessibilityHidden(true)
                }
                Text(detail)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SmartPlaylistCard: View {
    let title: String
    let detail: String
    let systemImage: String

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack {
                Image(systemName: systemImage)
                    .symbolVariant(.fill)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(width: PlaylistMetric.smartIcon, height: PlaylistMetric.smartIcon)
                    .background(.fill.tertiary, in: .circle)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(title)
                    .font(.headline)
                    .tracking(-0.2)
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
        }
        .padding(Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: PlaylistMetric.smartRadius, style: .continuous))
        .contentShape(.rect(cornerRadius: PlaylistMetric.smartRadius, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

private enum PlaylistMetric {
    static let cardRadius: CGFloat = 14
    static let rowArtwork: CGFloat = 56
    static let rowRadius: CGFloat = 10
    static let smartIcon: CGFloat = 40
    static let smartRadius: CGFloat = 20
    static let playButton: CGFloat = 36
}
#endif
