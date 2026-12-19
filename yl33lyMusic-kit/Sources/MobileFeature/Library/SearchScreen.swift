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
    @State private var genres: [GenreTile] = []

    var body: some View {
        Group {
            if text.trimmingCharacters(in: .whitespaces).isEmpty {
                genreGrid
                    .overlay {
                        if genres.isEmpty {
                            ContentUnavailableView(
                                "Search Your Library", systemImage: "magnifyingglass",
                                description: Text("Find artists, albums and songs, even without a connection to the server.")
                            )
                        }
                    }
            } else {
                LibrarySearchResults(session: session, text: text)
            }
        }
        .navigationTitle("Search")
        .searchable(text: $text, isPresented: $isSearching,
                    placement: .navigationBarDrawer(displayMode: .always), prompt: "Search Library")
        .autocorrectionDisabled()
        .onChange(of: activation) { isSearching = true }
        .task(id: session.content.revision) {
            genres = await GenreTile.tiles(genres: session.content.browser.genres, albums: session.content.albums)
        }
    }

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
}

struct HomeSearchScreen: View {
    let session: AppModel.Session
    let close: () -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            if text.trimmingCharacters(in: .whitespaces).isEmpty {
                Color.clear
            } else {
                LibrarySearchResults(session: session, text: text)
            }
        }
        .safeAreaBar(edge: .top, spacing: 0) {
            HStack(spacing: Spacing.s) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search Library", text: $text)
                    .focused($isFocused)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                if !text.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { text = "" }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, Spacing.m)
            .padding(.vertical, Spacing.s)
            .background(.fill.tertiary, in: .capsule)
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.xs)
        }
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Close", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
            }
        }
        .task { isFocused = true }
    }
}

struct LibrarySearchResults: View {
    let session: AppModel.Session
    let text: String

    @State private var found = LibrarySearch.Results()
    @State private var scope = Scope.topHits
    @Environment(Navigator.self) private var navigator: Navigator?

    private enum Scope: String, CaseIterable {
        case topHits, artists, albums, songs

        var title: LocalizedStringKey {
            switch self {
            case .topHits: "Top Hits"
            case .artists: "Artists"
            case .albums: "Albums"
            case .songs: "Songs"
            }
        }
    }

    private struct Inputs: Equatable {
        let query: String
        let revision: Int
        let playlists: [LibrarySearch.Playlist]
    }

    private static let artistLimit = 8
    private static let albumLimit = 30
    private static let trackLimit = 100

    var body: some View {
        let inputs = Inputs(
            query: text.trimmingCharacters(in: .whitespaces), revision: session.content.revision,
            playlists: session.playlists.all.map { LibrarySearch.Playlist(id: $0.id, name: $0.name) }
        )
        List {
            if found.query == inputs.query {
                switch scope {
                case .topHits: overview
                case .artists:
                    ForEach(found.artists) { artist in artistRow(artist) }
                case .albums:
                    ForEach(found.albums) { album in albumRow(album) }
                case .songs: songRows
                }
            }
        }
        .listStyle(.plain)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaBar(edge: .top, spacing: 0) {
            Picker("Search", selection: $scope) {
                ForEach(Scope.allCases, id: \.self) { category in
                    Text(category.title).tag(category)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, Spacing.l)
            .padding(.vertical, Spacing.s)
        }
        .overlay {
            if found.query == inputs.query, isEmpty {
                ContentUnavailableView.search(text: text)
                    .allowsHitTesting(false)
            }
        }
        .task(id: inputs) {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let result = await LibrarySearch.run(
                inputs.query, tracks: session.content.tracks, albums: session.content.albums, playlists: inputs.playlists
            )
            guard !Task.isCancelled else { return }
            found = result
        }
    }

    private var isEmpty: Bool {
        switch scope {
        case .topHits: found.isEmpty
        case .artists: found.artists.isEmpty
        case .albums: found.albums.isEmpty
        case .songs: found.tracks.isEmpty
        }
    }

    @ViewBuilder
    private var overview: some View {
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
                ForEach(found.artists.prefix(Self.artistLimit)) { artist in artistRow(artist) }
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
                songRows
            } header: {
                Text("Songs")
            } footer: {
                if found.tracks.count > Self.trackLimit {
                    Text("and \((found.tracks.count - Self.trackLimit).formatted()) more")
                }
            }
        }
        if !found.playlists.isEmpty {
            Section("Playlists") {
                ForEach(found.playlists) { playlist in
                    NavigationLink(value: MobileRoute.playlist(playlist.id)) {
                        Label(playlist.name, systemImage: "music.note.list")
                    }
                }
            }
        }
    }

    private var songRows: some View {
        let rows = scope == .songs ? found.tracks : Array(found.tracks.prefix(Self.trackLimit))
        return TrackRows(rows: rows, session: session)
    }

    private func artistRow(_ artist: LibrarySearch.Artist) -> some View {
        NavigationLink(value: MobileRoute.artist(key: artist.id, name: artist.name)) {
            HStack(spacing: Spacing.m) {
                ArtistImage(id: session.content.artistCovers.coverArt(artistKey: artist.id), size: .thumbnail, covers: session.covers)
                    .frame(width: CoverMetric.row, height: CoverMetric.row)
                Text(verbatim: artist.name)
            }
        }
    }

    private func albumRow(_ album: AlbumRow) -> some View {
        NavigationLink(value: MobileRoute.album(album.id)) {
            HStack(spacing: Spacing.m) {
                CoverView(id: album.coverArt, size: .thumbnail, covers: session.covers)
                    .frame(width: CoverMetric.row, height: CoverMetric.row)
                    .clipShape(.rect(cornerRadius: Radius.thumbnail))
                VStack(alignment: .leading) {
                    Text(album.name.isEmpty ? String(localized: "Unknown Album") : album.name)
                    Text(verbatim: album.artist)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }
        }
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
        case .playlist(let playlist):
            let ids = session.playlists.tracks(of: playlist.id)
            guard !ids.isEmpty else { return nil }
            let isCurrent = playback.isPlaying(fromAnyOrderOf: ids)
            return SearchTopHit(
                kind: String(localized: "Playlist"), title: playlist.name, subtitle: Formats.songCount(ids.count),
                coverID: session.content.rows(for: ids).first(where: { $0.coverArt != nil })?.coverArt,
                isPlaying: isCurrent && playback.isPlaying,
                open: { navigator?.show(.playlist(playlist.id)) },
                play: { isCurrent ? playback.togglePlayPause() : playback.playInOrder(ids) }
            )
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
        case .playlist(let playlist):
            collectionMenu { session.playlists.tracks(of: playlist.id) }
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

