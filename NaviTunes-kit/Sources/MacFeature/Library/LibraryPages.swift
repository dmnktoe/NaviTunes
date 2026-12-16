#if os(macOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI
import Tokens

/// The album and artist pages opened on top of the sidebar selection; the last one is shown.
/// Choosing something else in the sidebar, searching or revealing a song in the list closes them all.
@Observable
final class LibraryPageStack {
    private(set) var path: [LibraryPage] = []

    var current: LibraryPage? { path.last }

    func open(_ page: LibraryPage) {
        // A double-click arrives as two clicks: the same page only once.
        guard path.last != page else { return }
        path.append(page)
    }

    func back() {
        guard !path.isEmpty else { return }
        path.removeLast()
    }

    func reset() {
        guard !path.isEmpty else { return }
        path.removeAll()
    }

    var openAction: OpenLibraryPageAction { OpenLibraryPageAction(stack: self) }
}

/// Opens an album or artist page in the main window. Views get it from the environment, menus as a
/// focused value; without it they fall back to showing the album or artist in the song list.
nonisolated struct OpenLibraryPageAction: Sendable, Equatable {
    fileprivate let stack: LibraryPageStack

    @MainActor
    func callAsFunction(_ page: LibraryPage) {
        stack.open(page)
    }

    static func == (lhs: OpenLibraryPageAction, rhs: OpenLibraryPageAction) -> Bool {
        lhs.stack === rhs.stack
    }
}

private nonisolated struct OpenLibraryPageKey: EnvironmentKey {
    static let defaultValue: OpenLibraryPageAction? = nil
}

extension EnvironmentValues {
    nonisolated var openLibraryPage: OpenLibraryPageAction? {
        get { self[OpenLibraryPageKey.self] }
        set { self[OpenLibraryPageKey.self] = newValue }
    }
}

extension FocusedValues {
    /// For the Song menu, which lives outside the window's environment.
    @Entry var openLibraryPage: OpenLibraryPageAction?
}

/// The detail area of the main window: the open page with a way back, or else what the sidebar selects.
struct LibraryPageHost<Content: View>: View {
    let pages: LibraryPageStack
    let session: AppModel.Session
    let search: String
    let content: Content

    init(pages: LibraryPageStack, session: AppModel.Session, search: String, @ViewBuilder content: () -> Content) {
        self.pages = pages
        self.session = session
        self.search = search
        self.content = content()
    }

    var body: some View {
        Group {
            if let page = pages.current {
                VStack(spacing: 0) {
                    PageBackBar(pages: pages)
                    LibraryPageView(page: page, session: session, pages: pages)
                }
            } else {
                content
            }
        }
        .environment(\.openLibraryPage, pages.openAction)
        .focusedSceneValue(\.openLibraryPage, pages.openAction)
        .onChange(of: session.playlists.selection) {
            pages.reset()
        }
        // “Go to Current Song” and the artwork show the song in the list, which lies under the pages.
        .onChange(of: session.playlists.reveal) { _, wanted in
            if wanted != nil { pages.reset() }
        }
        .onChange(of: search) { _, text in
            if !text.isEmpty { pages.reset() }
        }
    }
}

/// The page for a `LibraryPage`.
private struct LibraryPageView: View {
    let page: LibraryPage
    let session: AppModel.Session
    let pages: LibraryPageStack

    var body: some View {
        switch page {
        case .album(let id):
            AlbumPageView(albumID: id, session: session, pages: pages)
                .id(page)
        case .artist(let key):
            ArtistPageView(artistKey: key, session: session, pages: pages)
                .id(page)
        }
    }
}

/// Above a page: the way back to where it was opened from.
private struct PageBackBar: View {
    let pages: LibraryPageStack

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    pages.back()
                } label: {
                    Label("Back", systemImage: "chevron.backward")
                }
                .buttonStyle(.borderless)
                .keyboardShortcut("[", modifiers: .command)
                .help("Back (⌘[)")
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Spacing.m)
            .frame(height: 27)
            Divider()
        }
    }
}

/// Play and Shuffle on the pages, as on the iPhone: Play turns shuffle off, Shuffle turns it on.
enum PagePlayback {
    static func play(_ trackIDs: [String], with playback: Playback) {
        guard !trackIDs.isEmpty else { return }
        playback.setShuffled(false)
        playback.play(trackIDs: trackIDs, startAt: 0)
    }

    static func shuffle(_ trackIDs: [String], with playback: Playback) {
        guard !trackIDs.isEmpty else { return }
        playback.setShuffled(true)
        playback.play(trackIDs: trackIDs)
    }
}

/// An album tile that opens the album's page; its context menu plays the album.
struct AlbumTileButton: View {
    let album: AlbumRow
    let session: AppModel.Session
    let pages: LibraryPageStack

    private var playback: Playback { session.playback }

    var body: some View {
        Button {
            pages.open(.album(album.id))
        } label: {
            AlbumTile(album: album, covers: session.covers)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: "\(album.name) – \(album.artist)"))
        .contextMenu {
            Button("Play") { playback.play(trackIDs: playback.albumTrackIDs(album.id), startAt: 0) }
            Button("Play Next") { playback.playNext(playback.albumTrackIDs(album.id)) }
            Button("Add to Up Next") { playback.enqueue(playback.albumTrackIDs(album.id)) }
            Divider()
            Button("Show Artist") { pages.open(.artist(album.artistKey)) }
        }
    }
}

/// The context menu of songs on the pages: the same actions as in the song list.
struct PageTrackMenu: View {
    /// The songs the menu applies to, in page order.
    let rows: [TrackRow]
    let session: AppModel.Session
    let pages: LibraryPageStack
    /// Plays the songs the way the page does for a double-click.
    let play: () -> Void

    @Environment(\.undoManager) private var undoManager

    var body: some View {
        if !rows.isEmpty {
            playItems
            Divider()
            editItems
            if rows.count == 1, let single = rows.first {
                Divider()
                showItems(single)
            }
        }
    }

    private var targetIDs: [String] { rows.map { $0.id } }

    @ViewBuilder
    private var playItems: some View {
        let ids = targetIDs
        let playlists = session.playlists
        Button("Play", action: play)
        Button("Play Next") { session.playback.playNext(ids) }
        Button("Add to Up Next") { session.playback.enqueue(ids) }
        Menu("Add to Playlist") {
            Button("New Playlist") { playlists.create(trackIDs: ids) }
            Divider()
            ForEach(playlists.editable) { list in
                Button(list.name) { playlists.add(ids, to: list.id, undoManager: undoManager) }
            }
        }
    }

    @ViewBuilder
    private var editItems: some View {
        let ids = targetIDs
        let content = session.content
        let commonRating = Set(rows.map { $0.rating }).count == 1 ? rows.first?.rating : nil
        let allStarred = rows.allSatisfy { $0.isStarred }
        Menu("Rating") {
            ForEach(Array(stride(from: 5, through: 0, by: -1)), id: \.self) { value in
                Toggle(
                    value == 0 ? String(localized: "None") : String(repeating: "★", count: value),
                    isOn: Binding(get: { commonRating == value }, set: { _ in content.setRating(value, for: ids, undoManager: undoManager) })
                )
            }
        }
        Button(allStarred ? String(localized: "Remove from Favorites") : String(localized: "Add to Favorites")) {
            content.setStarred(!allStarred, for: ids, undoManager: undoManager)
        }
    }

    @ViewBuilder
    private func showItems(_ row: TrackRow) -> some View {
        if let albumID = row.albumID {
            Button("Show Album") { pages.open(.album(albumID)) }
        }
        Button("Show Artist") { pages.open(.artist(row.albumArtistKey)) }
    }
}
#endif
