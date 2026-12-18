#if os(macOS)
import AppKit
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct LibraryLocation: Equatable {
    let root: SidebarItem
    let page: LibraryPage?
}

struct LibraryPageEntry: Identifiable, Equatable {
    let id: Int
    let location: LibraryLocation

    var page: LibraryPage? { location.page }
}

@Observable
final class LibraryPageStack {
    private static let liveDistance = 3
    private static let limit = 100

    private(set) var entries: [LibraryPageEntry] = []
    private(set) var index = -1
    @ObservationIgnored private var nextID = 0

    private var location: LibraryLocation? { entries.indices.contains(index) ? entries[index].location : nil }
    var root: SidebarItem? { location?.root }
    var currentEntry: LibraryPageEntry? { location?.page == nil ? nil : entries[index] }
    var current: LibraryPage? { location?.page }
    var canGoBack: Bool { index > 0 }
    var canGoForward: Bool { index < entries.count - 1 }
    var backHistory: [LibraryLocation] { canGoBack ? entries[..<index].reversed().map(\.location) : [] }
    var forwardHistory: [LibraryLocation] { canGoForward ? entries[(index + 1)...].map(\.location) : [] }

    var liveEntries: [LibraryPageEntry] {
        let lower = max(index - Self.liveDistance, 0)
        let upper = min(index + Self.liveDistance + 1, entries.count)
        return lower < upper ? entries[lower..<upper].filter { $0.page != nil } : []
    }

    func visit(_ root: SidebarItem) {
        push(LibraryLocation(root: root, page: nil))
    }

    func open(_ page: LibraryPage) {
        guard let root else { return }
        push(LibraryLocation(root: root, page: page))
    }

    func back(steps: Int = 1) {
        index -= min(steps, index)
    }

    func forward(steps: Int = 1) {
        index += min(steps, entries.count - 1 - index)
    }

    private func push(_ location: LibraryLocation) {
        guard location != self.location else { return }
        if canGoForward { entries.removeSubrange((index + 1)...) }
        entries.append(LibraryPageEntry(id: nextID, location: location))
        nextID += 1
        if entries.count > Self.limit { entries.removeFirst(entries.count - Self.limit) }
        index = entries.count - 1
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
        let current = pages.currentEntry
        ZStack {
            content
                .covered(current != nil)
            ForEach(pages.liveEntries) { entry in
                if let page = entry.page {
                    LibraryPageView(page: page, session: session, pages: pages)
                        .covered(entry != current)
                }
            }
        }
        .background(FocusRelease(shownEntry: current?.id))
        .environment(\.openLibraryPage, pages.openAction)
        .focusedSceneValue(\.openLibraryPage, pages.openAction)
        .focusedSceneValue(\.libraryHistory, pages.history)
        .onChange(of: session.playlists.selection, initial: true) { _, selection in
            let item = selection ?? .music
            if item != pages.root { pages.visit(item) }
        }
        .onChange(of: pages.root) { _, root in
            if let root, root != session.playlists.selection { session.playlists.selection = root }
        }
        .onChange(of: WindowState.shared.rootRequests) {
            pages.visit(session.playlists.selection ?? .music)
        }
        .onChange(of: session.playlists.reveal) { _, wanted in
            if wanted != nil { pages.visit(session.playlists.selection ?? .music) }
        }
        .onChange(of: search) { _, text in
            if !text.isEmpty { pages.visit(session.playlists.selection ?? .music) }
        }
    }
}

private extension View {
    func covered(_ isCovered: Bool) -> some View {
        opacity(isCovered ? 0 : 1)
            .allowsHitTesting(!isCovered)
            .accessibilityHidden(isCovered)
            .disabled(isCovered)
            .zIndex(isCovered ? 0 : 1)
    }
}

private struct FocusRelease: NSViewRepresentable {
    let shownEntry: Int?

    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ probe: Probe, context: Context) {
        guard probe.shownEntry != shownEntry else { return }
        probe.shownEntry = shownEntry
        probe.release()
    }

    final class Probe: NSView {
        var shownEntry: Int?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func release() {
            guard let window, let responder = window.firstResponder as? NSView else { return }
            var column: NSView? = self
            while let view = column, !(view.superview is NSSplitView) {
                column = view.superview
            }
            guard let column, responder.isDescendant(of: column) else { return }
            window.makeFirstResponder(nil)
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
        case .dailyMix:
            DailyMixPageView(session: session)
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
    var subtitle: String?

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
                    .pointerStyle(.link)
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
                    subtitle: subtitle,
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
    var subtitle: String?
    let openAlbum: () -> Void
    let openArtist: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Button(action: openAlbum) {
                Text(album.name.isEmpty ? String(localized: "Unknown Album") : album.name)
            }
            .font(Self.titleFont)
            if let subtitle {
                Text(verbatim: subtitle)
                    .font(Self.artistFont)
                    .foregroundStyle(.secondary)
            } else if album.artist.isEmpty {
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

