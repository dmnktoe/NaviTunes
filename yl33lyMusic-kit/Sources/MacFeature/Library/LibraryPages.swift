#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

@Observable
final class LibraryPageStack {
    private(set) var path: [LibraryPage] = []
    private var ahead: [LibraryPage] = []

    var current: LibraryPage? { path.last }
    var canGoBack: Bool { !path.isEmpty }
    var canGoForward: Bool { !ahead.isEmpty }
    var backHistory: [LibraryPage] { path.dropLast().reversed() }
    var forwardHistory: [LibraryPage] { ahead.reversed() }

    func open(_ page: LibraryPage) {
        guard path.last != page else { return }
        path.append(page)
        ahead.removeAll()
    }

    func back(steps: Int = 1) {
        let count = min(steps, path.count)
        guard count > 0 else { return }
        ahead.append(contentsOf: path.suffix(count).reversed())
        path.removeLast(count)
    }

    func forward(steps: Int = 1) {
        let count = min(steps, ahead.count)
        guard count > 0 else { return }
        path.append(contentsOf: ahead.suffix(count).reversed())
        ahead.removeLast(count)
    }

    func reset() {
        if !path.isEmpty { path.removeAll() }
        if !ahead.isEmpty { ahead.removeAll() }
    }

    var openAction: OpenLibraryPageAction { OpenLibraryPageAction(stack: self) }
    var history: LibraryHistory { LibraryHistory(stack: self, canGoBack: canGoBack, canGoForward: canGoForward) }
}

nonisolated struct LibraryHistory: Sendable, Equatable {
    fileprivate let stack: LibraryPageStack
    let canGoBack: Bool
    let canGoForward: Bool

    @MainActor
    func back() {
        stack.back()
    }

    @MainActor
    func forward() {
        stack.forward()
    }

    static func == (lhs: LibraryHistory, rhs: LibraryHistory) -> Bool {
        lhs.stack === rhs.stack && lhs.canGoBack == rhs.canGoBack && lhs.canGoForward == rhs.canGoForward
    }
}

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
    @Entry var openLibraryPage: OpenLibraryPageAction?
    @Entry var libraryHistory: LibraryHistory?
}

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
                LibraryPageView(page: page, session: session, pages: pages)
            } else {
                content
            }
        }
        .environment(\.openLibraryPage, pages.openAction)
        .focusedSceneValue(\.openLibraryPage, pages.openAction)
        .focusedSceneValue(\.libraryHistory, pages.history)
        .onChange(of: session.playlists.selection) {
            pages.reset()
        }
        .onChange(of: session.playlists.reveal) { _, wanted in
            if wanted != nil { pages.reset() }
        }
        .onChange(of: search) { _, text in
            if !text.isEmpty { pages.reset() }
        }
    }
}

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
        case .genre(let name):
            GenrePageView(genre: name, session: session)
                .id(page)
        }
    }
}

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

struct AlbumTileButton: View {
    let album: AlbumRow
    let session: AppModel.Session
    let pages: LibraryPageStack

    @State private var isHovered = false

    private var playback: Playback { session.playback }
    private var isCurrent: Bool { playback.track?.albumID == album.id }
    private var isPlayingHere: Bool { isCurrent && playback.isPlaying }

    var body: some View {
        Button {
            pages.open(.album(album.id))
        } label: {
            VStack(alignment: .leading, spacing: Spacing.s - Spacing.xxs) {
                CoverView(id: album.coverArt, size: .grid, covers: session.covers)
                    .clipShape(.rect(cornerRadius: Radius.tile))
                    .elevation(.tile)
                    .overlay(alignment: .bottomTrailing) {
                        if isHovered {
                            CoverPlayButton(
                                isPlayingHere ? String(localized: "Pause") : String(localized: "Play \(album.name)"),
                                isPlaying: isPlayingHere,
                                action: play
                            )
                            .allowsWindowActivationEvents(true)
                            .padding(Spacing.s)
                            .transition(.scale(scale: 0.7).combined(with: .opacity))
                        }
                    }
                AlbumNameLinks(
                    album: album,
                    openAlbum: { pages.open(.album(album.id)) },
                    openArtist: { pages.open(.artist(album.artistKey)) }
                )
            }
            .accessibilityElement(children: .combine)
            .animation(Motion.quick, value: isHovered)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAction(named: Text("Show Artist")) { pages.open(.artist(album.artistKey)) }
        .onHover { isHovered = $0 }
        .help(Text(verbatim: "\(album.name) – \(album.artist)"))
        .contextMenu {
            Button("Play") { playback.play(trackIDs: playback.albumTrackIDs(album.id), startAt: 0) }
            Button("Play Next") { playback.playNext(playback.albumTrackIDs(album.id)) }
            Button("Add to Up Next") { playback.enqueue(playback.albumTrackIDs(album.id)) }
            Divider()
            Button("Show Artist") { pages.open(.artist(album.artistKey)) }
        }
    }

    private func play() {
        if isCurrent {
            playback.togglePlayPause()
        } else {
            playback.play(trackIDs: playback.albumTrackIDs(album.id), startAt: 0)
        }
    }
}

struct AlbumNameLinks: View {
    static let titleFont = Font.body.weight(.semibold)
    static let artistFont = Font.callout

    let album: AlbumRow
    let openAlbum: () -> Void
    let openArtist: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Button(action: openAlbum) {
                Text(album.name.isEmpty ? String(localized: "Unknown Album") : album.name)
            }
            .font(Self.titleFont)
            if album.artist.isEmpty {
                Text("Unknown Artist")
                    .font(Self.artistFont)
                    .foregroundStyle(.secondary)
            } else {
                Button(action: openArtist) {
                    Text(verbatim: album.artist)
                }
                .font(Self.artistFont)
                .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plainLink)
        .lineLimit(1)
    }
}

struct PageTrackMenu: View {
    let rows: [TrackRow]
    let session: AppModel.Session
    let pages: LibraryPageStack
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
        let artists = row.linkedArtists
        if artists.count > 1 {
            Menu("Show Artist") {
                ForEach(artists) { artist in
                    Button(artist.name) { pages.open(.artist(artist.key)) }
                }
            }
        } else if let artist = artists.first {
            Button("Show Artist") { pages.open(.artist(artist.key)) }
        }
    }
}
#endif

