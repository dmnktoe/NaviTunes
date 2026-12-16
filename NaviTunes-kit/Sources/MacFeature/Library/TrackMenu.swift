#if os(macOS)
import AppKit
import LibraryStore
import NaviTunesCore
import SwiftUI

/// The songs selected in the song list, for the context menu and the Song menu.
struct TrackMenuContext {
    var ids: Set<TrackRow.ID>
    /// The selection in list order.
    var ordered: () -> [String]
    var content: LibraryContent
    var playlists: PlaylistsModel
    var reveal: (BrowserSelection) -> Void
    var playback: Playback
    /// Plays the selection the way the list does for “Play”.
    var play: () -> Void
    /// Moves the selection in a playlist by one place (−1 up, +1 down).
    var move: ((Int) -> Void)?
    var downloads: DownloadsModel?
}

extension FocusedValues {
    @Entry var trackMenu: TrackMenuContext?
}

/// Play, rating, favorite and “show” for the selected songs. Without a selection the items are disabled.
struct TrackMenuItems: View {
    let context: TrackMenuContext?
    /// “Show Album” and “Show Artist” open the pages; without it they show the songs in the list.
    var openPage: OpenLibraryPageAction? = nil
    /// For what needs the server, such as “Play Similar Songs”.
    var session: AppModel.Session?

    @Environment(\.undoManager) private var environmentUndoManager

    /// In the menu bar there may be no view around the menu: there the key window's undo manager applies.
    private var undoManager: UndoManager? { environmentUndoManager ?? NSApp.keyWindow?.undoManager }

    var body: some View {
        let rows = context.map { $0.content.rows(for: $0.ids) } ?? []
        let trackIDs = rows.map(\.id)
        let commonRating = Set(rows.map(\.rating)).count == 1 ? rows[0].rating : nil
        let allStarred = !rows.isEmpty && rows.allSatisfy(\.isStarred)
        let single = rows.count == 1 ? rows.first : nil

        Button("Play") { context?.play() }
            .disabled(rows.isEmpty)
        Button("Play Next") { context?.playback.playNext(context?.ordered() ?? []) }
            .disabled(rows.isEmpty)
        Button("Add to Up Next") { context?.playback.enqueue(context?.ordered() ?? []) }
            .disabled(rows.isEmpty)
        Button("Play Similar Songs") {
            guard let single, let session else { return }
            Task { await session.playSimilar(to: single) }
        }
        .disabled(single == nil || session == nil)
        let lists = context?.playlists.editable ?? []
        Menu("Add to Playlist") {
            Button("New Playlist") { context?.playlists.create(trackIDs: context?.ordered() ?? []) }
            Divider()
            ForEach(lists) { list in
                Button(list.name) { context?.playlists.add(context?.ordered() ?? [], to: list.id, undoManager: undoManager) }
            }
        }
        .disabled(rows.isEmpty)
        // Reordering without the mouse; with the mouse, dragging is enough.
        Button("Move Up in Playlist") { context?.move?(-1) }
            .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            .disabled(context?.move == nil)
        Button("Move Down in Playlist") { context?.move?(1) }
            .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            .disabled(context?.move == nil)

        Divider()

        Menu("Rating") {
            ForEach(Array(stride(from: 5, through: 0, by: -1)), id: \.self) { value in
                Toggle(
                    value == 0 ? String(localized: "None") : String(repeating: "★", count: value),
                    isOn: Binding(get: { commonRating == value }, set: { _ in context?.content.setRating(value, for: trackIDs, undoManager: undoManager) })
                )
            }
        }
        .disabled(rows.isEmpty)

        Button(allStarred ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites")) {
            context?.content.setStarred(!allStarred, for: trackIDs, undoManager: undoManager)
        }
        .disabled(rows.isEmpty)

        let downloads = context?.downloads
        let allDownloaded = !rows.isEmpty && rows.allSatisfy { downloads?.isDownloaded($0.id) == true }
        Button(allDownloaded ? String(localized: "Remove Download") : String(localized: "Download")) {
            if allDownloaded { downloads?.remove(trackIDs: trackIDs) } else { downloads?.download(trackIDs: trackIDs) }
        }
        .disabled(rows.isEmpty || downloads == nil)

        Divider()

        Button("Show Album") {
            if let single, let albumID = single.albumID, let openPage {
                openPage(.album(albumID))
            } else if let single {
                context?.reveal(BrowserSelection(artistKey: single.albumArtistKey, albumID: single.albumID))
            }
        }
        .disabled(single?.albumID == nil)

        Button("Show Artist") {
            if let single, let openPage {
                openPage(.artist(single.albumArtistKey))
            } else if let single {
                context?.reveal(BrowserSelection(artistKey: single.albumArtistKey))
            }
        }
        .disabled(single == nil)

        LibraryToolsMenuItems(context: context)
    }
}

/// “New Playlist” in the File menu. There is no second main window, so there is no “New Window” either.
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

/// The Song menu in the menu bar.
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
    /// Name of the column, in the table header and in the Sort By menu.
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

    /// Order in the menu: the same as the columns of the song list.
    static let menuOrder: [TrackSortField] = [
        .title, .duration, .artist, .album, .genre, .rating, .playCount,
        .favorite, .year, .trackNumber, .albumArtist, .dateAdded, .lastPlayed, .bitRate, .format, .size,
    ]
}
#endif
