#if os(iOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI
import Tokens

/// Albums as a grid: all of them, those of an artist or those of a genre.
struct AlbumGridScreen: View {
    /// Which albums the grid shows.
    nonisolated enum Scope: Hashable, Sendable {
        case all
        /// Key of the album artist (`AlbumRow.artistKey`).
        case artist(String)
        case genre(String)
    }

    nonisolated enum Order: String, CaseIterable, Identifiable, Sendable {
        case artist, name, year, dateAdded

        var id: String { rawValue }

        var title: String {
            switch self {
            case .artist: String(localized: "Artist")
            case .name: String(localized: "Album Name")
            case .year: String(localized: "Year")
            case .dateAdded: String(localized: "Recently Added")
            }
        }
    }

    let session: AppModel.Session
    let title: String
    let scope: Scope

    @AppStorage("mobileAlbumOrder", store: AppProfile.defaults) private var storedOrder = Order.artist.rawValue
    @State private var albums: [AlbumRow] = []
    @State private var isReady = false

    private struct Inputs: Equatable {
        var revision: Int
        var order: String
    }

    private var order: Order { Order(rawValue: storedOrder) ?? .artist }
    private var playback: Playback { session.playback }

    private static let columns = [
        GridItem(.adaptive(minimum: CoverMetric.tileMinimum, maximum: CoverMetric.tileMaximum), spacing: Spacing.l, alignment: .top)
    ]

    var body: some View {
        ScrollView {
            if scope != .all, !albums.isEmpty {
                PlayShuffleButtons(
                    play: { playback.playInOrder(scopeTrackIDs()) },
                    shuffle: { playback.playShuffled(scopeTrackIDs()) }
                )
                .padding(.horizontal, Spacing.l)
                .padding(.bottom, Spacing.s)
            }
            LazyVGrid(columns: Self.columns, spacing: Spacing.xl) {
                ForEach(albums) { album in
                    NavigationLink(value: MobileRoute.album(album.id)) {
                        AlbumTile(album: album, covers: session.covers)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button("Play", systemImage: "play") {
                            playback.playInOrder(playback.albumTrackIDs(album.id))
                        }
                        Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") {
                            playback.playNext(playback.albumTrackIDs(album.id))
                        }
                        Button("Play Last", systemImage: "text.line.last.and.arrowtriangle.forward") {
                            playback.enqueue(playback.albumTrackIDs(album.id))
                        }
                    }
                }
            }
            .padding(.horizontal, Spacing.l)
            .padding(.bottom, Spacing.xl)
        }
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Sort", systemImage: "arrow.up.arrow.down") {
                    Picker("Sort By", selection: $storedOrder) {
                        ForEach(Order.allCases) { order in
                            Text(order.title).tag(order.rawValue)
                        }
                    }
                }
            }
        }
        .task(id: Inputs(revision: session.content.revision, order: storedOrder)) {
            albums = await Self.arrange(session.content.albums, scope: scope, order: order)
            isReady = true
        }
        .overlay {
            if isReady, albums.isEmpty {
                ContentUnavailableView("No Albums", systemImage: "square.stack")
            }
        }
    }

    /// All tracks of the artist or genre, album by album.
    private func scopeTrackIDs() -> [String] {
        let filter: TrackFilter
        switch scope {
        case .all: filter = TrackFilter()
        case .artist(let key): filter = TrackFilter(artistKey: key)
        case .genre(let name): filter = TrackFilter(genre: name)
        }
        return filter.apply(to: session.content.tracks).sorted(using: TrackSort(.album)).map(\.id)
    }

    /// `albums` arrives sorted by artist, year and name (the order of `LibraryContent`).
    @concurrent
    private nonisolated static func arrange(_ albums: [AlbumRow], scope: Scope, order: Order) async -> [AlbumRow] {
        let shown: [AlbumRow]
        switch scope {
        case .all: shown = albums
        case .artist(let key): shown = albums.filter { $0.artistKey == key }
        case .genre(let name): shown = albums.filter { $0.genres.contains(name) }
        }
        switch order {
        case .artist:
            return shown
        case .name:
            return shown.sorted { ($0.sortName, $0.id) < ($1.sortName, $1.id) }
        case .year:
            return shown.sorted { ($1.year, $0.sortName, $0.id) < ($0.year, $1.sortName, $1.id) }
        case .dateAdded:
            return shown.sorted { ($0.dateAdded ?? .distantPast, $0.id) > ($1.dateAdded ?? .distantPast, $1.id) }
        }
    }
}
#endif
