#if os(iOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct SearchScreen: View {
    let session: AppModel.Session
    var activation = 0

    @State private var text = ""
    @State private var isSearching = false
    @State private var found = LibrarySearch.Results()
    @State private var genres: [GenreTile] = []
    @Environment(Navigator.self) private var navigator: Navigator?

    private struct Inputs: Equatable {
        var text: String
        var revision: Int
    }

    private static let artistLimit = 8
    private static let albumLimit = 30
    private static let trackLimit = 100

    var body: some View {
        Group {
            if isBrowsing {
                genreGrid
            } else {
                results
            }
        }
        .navigationTitle("Search")
        .searchable(text: $text, isPresented: $isSearching, prompt: "Artists, Albums, Songs")
        .autocorrectionDisabled()
        .onChange(of: activation) { isSearching = true }
        .task(id: session.content.revision) {
            genres = await GenreTile.tiles(genres: session.content.browser.genres, albums: session.content.albums)
        }
        .task(id: Inputs(text: text, revision: session.content.revision)) {
            let query = text.trimmingCharacters(in: .whitespaces)
            guard !query.isEmpty else {
                found = LibrarySearch.Results()
                return
            }
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let result = await LibrarySearch.run(query, tracks: session.content.tracks, albums: session.content.albums)
            guard !Task.isCancelled else { return }
            found = result
        }
        .overlay {
            if isBrowsing, genres.isEmpty {
                ContentUnavailableView(
                    "Search Your Library", systemImage: "magnifyingglass",
                    description: Text("Find artists, albums and songs, even without a connection to the server.")
                )
            } else if !isBrowsing, found.query == text.trimmingCharacters(in: .whitespaces), found.isEmpty {
                ContentUnavailableView.search(text: text)
            }
        }
    }

    private var isBrowsing: Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }

    private var genreGrid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.m) {
                if !genres.isEmpty {
                    Text("Browse Genres")
                        .font(.title2.bold())
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: Spacing.m), GridItem(.flexible(), spacing: Spacing.m)], spacing: Spacing.m) {
                    ForEach(Array(genres.enumerated()), id: \.element.id) { index, genre in
                        NavigationLink(value: MobileRoute.genre(genre.name)) {
                            GenreTileView(genre: genre, color: GenreTileView.color(at: index), covers: session.covers)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, Spacing.l)
            .padding(.top, Spacing.s)
            .padding(.bottom, Spacing.xxl)
        }
    }

    private var results: some View {
        List {
            if let top = found.top, let hit = topHit(top) {
                Section("Top Result") {
                    SearchTopResult(hit: hit, covers: session.covers) { topMenu(top) }
                        .listRowInsets(EdgeInsets(top: Spacing.s, leading: Spacing.l, bottom: Spacing.s, trailing: Spacing.l))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            }
            if !found.artists.isEmpty {
                Section("Artists") {
                    ForEach(found.artists.prefix(Self.artistLimit)) { artist in
                        NavigationLink(value: MobileRoute.artist(key: artist.id, name: artist.name)) {
                            Label(artist.name, systemImage: "music.mic")
                        }
                    }
                }
            }
            if !found.albums.isEmpty {
                Section("Albums") {
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: Spacing.l) {
                            ForEach(found.albums.prefix(Self.albumLimit)) { album in
                                NavigationLink(value: MobileRoute.album(album.id)) {
                                    AlbumTile(album: album, covers: session.covers)
                                        .frame(width: CoverMetric.shelf)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, Spacing.l)
                        .padding(.vertical, Spacing.s)
                    }
                    .scrollIndicators(.hidden)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            if !found.tracks.isEmpty {
                Section {
                    TrackRows(rows: Array(found.tracks.prefix(Self.trackLimit)), session: session)
                } header: {
                    Text("Songs")
                } footer: {
                    if found.tracks.count > Self.trackLimit {
                        Text("and \((found.tracks.count - Self.trackLimit).formatted()) more")
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    private var shownTrackIDs: [String] {
        found.tracks.prefix(Self.trackLimit).map(\.id)
    }

    private func topHit(_ top: LibrarySearch.TopResult) -> SearchTopHit? {
        let playback = session.playback
        switch top {
        case .artist(let artist):
            let route = MobileRoute.artist(key: artist.id, name: artist.name)
            let isCurrent = playback.track?.involves(artistKey: artist.id) == true
                && playback.isPlaying(from: artistTrackIDs(artist.id))
            return SearchTopHit(
                kind: String(localized: "Artist"), title: artist.name, subtitle: albumCount(artist.albumCount),
                coverID: session.content.artistCovers.coverArt(artistKey: artist.id), isRound: true,
                isPlaying: isCurrent && playback.isPlaying,
                open: { navigator?.show(route) },
                play: { isCurrent ? playback.togglePlayPause() : playback.playInOrder(artistTrackIDs(artist.id)) }
            )
        case .album(let album):
            let isCurrent = playback.track?.albumID == album.id
                && playback.isPlaying(fromAnyOrderOf: playback.albumTrackIDs(album.id))
            return SearchTopHit(
                kind: String(localized: "Album"),
                title: album.name.isEmpty ? String(localized: "Unknown Album") : album.name, subtitle: album.artist,
                coverID: album.coverArt,
                isPlaying: isCurrent && playback.isPlaying,
                open: { navigator?.show(.album(album.id)) },
                play: { isCurrent ? playback.togglePlayPause() : playback.playInOrder(playback.albumTrackIDs(album.id)) }
            )
        case .track(let track):
            let isCurrent = playback.track?.id == track.id
            return SearchTopHit(
                kind: String(localized: "Song"), title: track.title, subtitle: track.artist, coverID: track.coverArt,
                isPlaying: isCurrent && playback.isPlaying,
                open: { play(track.id) },
                play: { isCurrent ? playback.togglePlayPause() : play(track.id) }
            )
        case .playlist:
            return nil
        }
    }

    @ViewBuilder
    private func topMenu(_ top: LibrarySearch.TopResult) -> some View {
        switch top {
        case .artist(let artist):
            collectionMenu { artistTrackIDs(artist.id) }
        case .album(let album):
            collectionMenu { session.playback.albumTrackIDs(album.id) }
        case .track(let track):
            TrackMenu(track: track, session: session)
        case .playlist:
            EmptyView()
        }
    }

    @ViewBuilder
    private func collectionMenu(_ ids: @escaping () -> [String]) -> some View {
        let playback = session.playback
        Button("Play", systemImage: "play") { playback.playInOrder(ids()) }
        Button("Shuffle", systemImage: "shuffle") { playback.playShuffled(ids()) }
        Button("Play Next", systemImage: "text.line.first.and.arrowtriangle.forward") { playback.playNext(ids()) }
        Button("Play Last", systemImage: "text.line.last.and.arrowtriangle.forward") { playback.enqueue(ids()) }
    }

    private func play(_ trackID: String) {
        let queue = shownTrackIDs.contains(trackID) ? shownTrackIDs : [trackID]
        session.playback.play(trackIDs: queue, startAt: queue.firstIndex(of: trackID) ?? 0)
    }

    private func artistTrackIDs(_ key: String) -> [String] {
        TrackFilter(artistKey: key).apply(to: session.content.tracks).sorted(using: TrackSort(.album)).map(\.id)
    }

    private func albumCount(_ count: Int) -> String {
        count == 1 ? String(localized: "1 album") : String(localized: "\(count.formatted()) albums")
    }
}
#endif

