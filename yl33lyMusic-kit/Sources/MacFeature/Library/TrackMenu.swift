#if os(macOS)
import AppKit
import LibraryStore
import yl33lyMusicCore
import SwiftUI

struct TrackMenuContext {
    var ids: Set<TrackRow.ID>
    var ordered: () -> [String]
    var content: LibraryContent
    var playlists: PlaylistsModel
    var reveal: (BrowserSelection) -> Void
    var playback: Playback
    var play: () -> Void
    var move: ((Int) -> Void)?
    var downloads: DownloadsModel?
}

extension FocusedValues {
    @Entry var trackMenu: TrackMenuContext?
}

extension View {
    func trackMenuContext(_ context: TrackMenuContext) -> some View {
        modifier(TrackMenuPublisher(context: context))
    }
}

private struct TrackMenuPublisher: ViewModifier {
    let context: TrackMenuContext

    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content.focusedSceneValue(\.trackMenu, isEnabled ? context : nil)
    }
}

extension View {
    func symbolContextMenu<Items: View>(@ViewBuilder items: () -> Items) -> some View {
        contextMenu {
            items().labelStyle(.titleAndIcon)
        }
    }

    func symbolContextMenu<ID: Hashable, Items: View>(
        forSelectionType: ID.Type,
        @ViewBuilder items: @escaping (Set<ID>) -> Items,
        primaryAction: ((Set<ID>) -> Void)? = nil
    ) -> some View {
        contextMenu(forSelectionType: forSelectionType) { selection in
            items(selection).labelStyle(.titleAndIcon)
        } primaryAction: { selection in
            primaryAction?(selection)
        }
    }
}

enum TrackMenuIcon {
    static let play = "play.fill"
    static let playNext = "text.line.first.and.arrowtriangle.forward"
    static let enqueue = "text.line.last.and.arrowtriangle.forward"
    static let playlist = "text.badge.plus"
    static let newPlaylist = "plus"
    static let rating = "star"
    static let favorite = "heart"
    static let unfavorite = "heart.slash"
    static let download = "arrow.down.circle"
    static let removeDownload = "trash"
    static let album = "square.stack"
    static let artist = "music.mic"
    static let info = "info.circle"
    static let export = "square.and.arrow.up"
}

struct TrackPlaybackMenuItems: View {
    let play: () -> Void
    let playNext: () -> Void
    let enqueue: () -> Void

    var body: some View {
        Button("Play", systemImage: TrackMenuIcon.play, action: play)
        Button("Play Next", systemImage: TrackMenuIcon.playNext, action: playNext)
        Button("Add to Up Next", systemImage: TrackMenuIcon.enqueue, action: enqueue)
    }
}

struct TrackEditMenuItems: View {
    let rows: [TrackRow]
    let content: LibraryContent?
    let undoManager: UndoManager?

    var body: some View {
        let ids = rows.map(\.id)
        let commonRating = Set(rows.map { $0.rating }).count == 1 ? rows.first?.rating : nil
        let allStarred = !rows.isEmpty && rows.allSatisfy { $0.isStarred }
        Menu("Rating", systemImage: TrackMenuIcon.rating) {
            ForEach(Array(stride(from: 5, through: 0, by: -1)), id: \.self) { value in
                Toggle(
                    value == 0 ? String(localized: "None") : String(repeating: "★", count: value),
                    isOn: Binding(get: { commonRating == value }, set: { _ in content?.setRating(value, for: ids, undoManager: undoManager) })
                )
            }
        }
        Button(allStarred ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites"),
               systemImage: allStarred ? TrackMenuIcon.unfavorite : TrackMenuIcon.favorite) {
            content?.setStarred(!allStarred, for: ids, undoManager: undoManager)
        }
    }
}

struct TrackMenuItems: View {
    let context: TrackMenuContext?
    var openPage: OpenLibraryPageAction? = nil
    var session: AppModel.Session?

    @Environment(\.undoManager) private var environmentUndoManager

    private var undoManager: UndoManager? { environmentUndoManager ?? NSApp.keyWindow?.undoManager }

    var body: some View {
        items.labelStyle(.titleAndIcon)
    }

    @ViewBuilder
    private var items: some View {
        let rows = context.map { $0.content.rows(for: $0.ids) } ?? []
        let trackIDs = rows.map(\.id)
        let single = rows.count == 1 ? rows.first : nil

        TrackPlaybackMenuItems(play: { context?.play() }, playNext: {
            context?.playback.playNext(context?.ordered() ?? [])
        }, enqueue: {
            context?.playback.enqueue(context?.ordered() ?? [])
        })
        .disabled(rows.isEmpty)
        Button("Play Similar Songs", systemImage: "sparkles") {
            guard let single, let session else { return }
            Task { await session.playSimilar(to: single) }
        }
        .disabled(single == nil || session == nil)
        let lists = context?.playlists.editable ?? []
        Menu("Add to Playlist", systemImage: TrackMenuIcon.playlist) {
            Button("New Playlist", systemImage: TrackMenuIcon.newPlaylist) { context?.playlists.create(trackIDs: context?.ordered() ?? []) }
            Divider()
            ForEach(lists) { list in
                Button(list.name) { context?.playlists.add(context?.ordered() ?? [], to: list.id, undoManager: undoManager) }
            }
        }
        .disabled(rows.isEmpty)
        Button("Move Up in Playlist", systemImage: "arrow.up") { context?.move?(-1) }
            .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            .disabled(context?.move == nil)
        Button("Move Down in Playlist", systemImage: "arrow.down") { context?.move?(1) }
            .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            .disabled(context?.move == nil)

        Divider()

        TrackEditMenuItems(rows: rows, content: context?.content, undoManager: undoManager)
            .disabled(rows.isEmpty)

        let downloads = context?.downloads
        let allDownloaded = !rows.isEmpty && rows.allSatisfy { downloads?.isDownloaded($0.id) == true }
        Button(
            allDownloaded ? String(localized: "Remove Download") : String(localized: "Download"),
            systemImage: allDownloaded ? TrackMenuIcon.removeDownload : TrackMenuIcon.download
        ) {
            if allDownloaded { downloads?.remove(trackIDs: trackIDs) } else { downloads?.download(trackIDs: trackIDs) }
        }
        .disabled(rows.isEmpty || downloads == nil)

        Divider()

        Button("Show Album", systemImage: TrackMenuIcon.album) {
            if let single, let albumID = single.albumID, let openPage {
                openPage(.album(albumID))
            } else if let single {
                context?.reveal(BrowserSelection(artistKey: single.albumArtistKey, albumID: single.albumID))
            }
        }
        .disabled(single?.albumID == nil)

        if let artists = single?.linkedArtists, artists.count > 1 {
            Menu("Show Artist", systemImage: TrackMenuIcon.artist) {
                ForEach(artists) { artist in
                    Button(artist.name) { showArtist(artist.key) }
                }
            }
        } else {
            Button("Show Artist", systemImage: TrackMenuIcon.artist) {
                if let key = single?.linkedArtists.first?.key { showArtist(key) }
            }
            .disabled(single == nil)
        }

        LibraryToolsMenuItems(context: context)
    }

    private func showArtist(_ key: String) {
        if let openPage {
            openPage(.artist(key))
        } else {
            context?.reveal(BrowserSelection(artistKey: key))
        }
    }
}

struct PlaylistCommands: Commands {
    let app: AppModel
    @FocusedValue(\.trackMenu) private var context

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Playlist") { app.session?.playlists.create() }
                .keyboardShortcut("n")
                .disabled(app.session == nil)
            Button("New Playlist from Selection") {
                app.session?.playlists.create(trackIDs: context?.ordered() ?? [])
            }
            .keyboardShortcut("n", modifiers: [.command, .shift])
            .disabled(context?.ids.isEmpty ?? true)
            PlaylistFileMenuItems(app: app)
        }
    }
}

struct TrackCommands: Commands {
    let app: AppModel
    @FocusedValue(\.trackMenu) private var context
    @FocusedValue(\.openLibraryPage) private var openPage

    var body: some Commands {
        CommandMenu("Song") {
            TrackMenuItems(context: context, openPage: openPage, session: app.session)
        }
    }
}

extension TrackSortField {
    var title: String {
        switch self {
        case .title: String(localized: "Title")
        case .artist: String(localized: "Artist")
        case .album: String(localized: "Album")
        case .albumArtist: String(localized: "Album Artist")
        case .genre: String(localized: "Genre")
        case .year: String(localized: "Year")
        case .trackNumber: String(localized: "Track #")
        case .duration: String(localized: "Time")
        case .rating: String(localized: "Rating")
        case .favorite: String(localized: "Favorite")
        case .playCount: String(localized: "Plays")
        case .dateAdded: String(localized: "Date Added")
        case .lastPlayed: String(localized: "Last Played")
        case .bitRate: String(localized: "Bit Rate")
        case .format: String(localized: "Format")
        case .size: String(localized: "Size")
        }
    }

    static let menuOrder: [TrackSortField] = [
        .title, .duration, .artist, .album, .genre, .rating, .playCount,
        .favorite, .year, .trackNumber, .albumArtist, .dateAdded, .lastPlayed, .bitRate, .format, .size,
    ]
}
#endif

