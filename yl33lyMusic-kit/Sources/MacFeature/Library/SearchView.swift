#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

enum SearchScope: Hashable, CaseIterable, Identifiable {
    case all
    case songs
    case artists
    case albums
    case playlists

    var id: Self { self }

    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .songs: String(localized: "Songs")
        case .artists: String(localized: "Artists")
        case .albums: String(localized: "Albums")
        case .playlists: String(localized: "Playlists")
        }
    }
}

struct SearchView: View {
    let query: String
    @Binding var scope: SearchScope
    let session: AppModel.Session
    let pages: LibraryPageStack
    let leave: () -> Void

    @State private var found = LibrarySearch.Results()
    @State private var selection = Set<TrackRow.ID>()
    @State private var width: CGFloat = 0

    private struct Inputs: Equatable {
        var query: String
        var revision: Int
        var isLoaded: Bool
        var playlists: [LibrarySearch.Playlist]
    }

    private var content: LibraryContent { session.content }
    private var playback: Playback { session.playback }
    private var playlists: PlaylistsModel { session.playlists }
    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        Group {
            if !content.isLoaded {
                ProgressView("Loading Library…")
            } else {
                VStack(spacing: 0) {
                    header
                    results
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .overlay {
                            if found.query == trimmed, isScopeEmpty {
                                ContentUnavailableView.search(text: trimmed)
                            }
                        }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: Inputs(
            query: trimmed, revision: content.revision, isLoaded: content.isLoaded,
            playlists: playlists.all.map { LibrarySearch.Playlist(id: $0.id, name: $0.name) }
        )) {
            await search()
        }
        .trackMenuContext(TrackMenuContext(
            ids: selection, ordered: { found.tracks.map(\.id).filter { selection.contains($0) } },
            content: content, playlists: playlists, reveal: { reveal($0) },
            playback: playback, play: { play(selection) }, downloads: session.downloads
        ))
    }

    private var isScopeEmpty: Bool {
        switch scope {
        case .all: found.isEmpty
        case .songs: found.tracks.isEmpty
        case .artists: found.artists.isEmpty
        case .albums: found.albums.isEmpty
        case .playlists: found.playlists.isEmpty
        }
    }

    private func search() async {
        let query = trimmed
        guard !query.isEmpty, content.isLoaded else { return }
        if !found.query.isEmpty {
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled else { return }
        }
        let result = await LibrarySearch.run(
            query, tracks: content.tracks, albums: content.albums,
            playlists: playlists.all.map { LibrarySearch.Playlist(id: $0.id, name: $0.name) }
        )
        guard !Task.isCancelled else { return }
        found = result
        selection.formIntersection(result.tracks.map(\.id))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            Text("Results for “\(trimmed)”")
                .font(.largeTitle.weight(.bold))
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Picker(selection: $scope) {
                ForEach(SearchScope.allCases) { scope in
                    Text(scope.title).tag(scope)
                }
            } label: {
                Text("Search")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Spacing.xl)
        .padding(.top, Spacing.l)
        .padding(.bottom, Spacing.s)
    }

    @ViewBuilder
    private var results: some View {
        switch scope {
        case .all:
            overview
        case .songs:
            trackMenu(List(selection: $selection) { songRows(found.tracks) }.listStyle(.inset))
        case .artists:
            grid { ForEach(found.artists) { artistTile($0) } }
        case .albums:
            grid { ForEach(found.albums) { AlbumTileButton(album: $0, session: session, pages: pages) } }
        case .playlists:
            grid { ForEach(foundPlaylists) { playlistCard($0) } }
        }
    }

    private var overview: some View {
        trackMenu(
            List(selection: $selection) {
                if let top = found.top {
                    shelfRow {
                        VStack(alignment: .leading, spacing: Spacing.m) {
                            sectionHeader("Top Result")
                            topResult(top)
                        }
                    }
                }
                if !found.tracks.isEmpty {
                    shelfRow { sectionHeader("Songs", more: .songs) }
                    songRows(Array(found.tracks.prefix(Self.songLimit)))
                }
                if !found.artists.isEmpty {
                    shelfRow {
                        shelf("Artists", more: .artists) {
                            ForEach(found.artists.prefix(columns.count)) { artistTile($0) }
                        }
                    }
                }
                if !found.albums.isEmpty {
                    shelfRow {
                        shelf("Albums", more: .albums) {
                            ForEach(found.albums.prefix(columns.count)) { AlbumTileButton(album: $0, session: session, pages: pages) }
                        }
                    }
                }
                if !found.playlists.isEmpty {
                    shelfRow {
                        shelf("Playlists", more: .playlists) {
                            ForEach(foundPlaylists.prefix(columns.count)) { playlistCard($0) }
                        }
                    }
                }
            }
            .listStyle(.inset)
        )
    }

    private func shelfRow(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .padding(.top, Spacing.l)
            .padding(.bottom, Spacing.xs)
            .listRowSeparator(.hidden)
            .selectionDisabled()
    }

    private func shelf(_ title: LocalizedStringKey, more: SearchScope, @ViewBuilder items: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            sectionHeader(title, more: more)
            LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.xl) {
                items()
            }
        }
    }

    private func grid(@ViewBuilder _ items: () -> some View) -> some View {
        ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.xl) {
                items()
            }
            .padding(.horizontal, Spacing.xl)
            .padding(.top, Spacing.m)
            .padding(.bottom, Spacing.xl)
        }
    }

    private func sectionHeader(_ title: LocalizedStringKey, more: SearchScope? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: Spacing.m)
            if let more {
                Button("Show All") { scope = more }
                    .buttonStyle(.accentLink)
            }
        }
    }

    private var columns: [GridItem] {
        let available = width - Spacing.xl * 2
        let count = max(Self.minimumColumns, Int((available + Spacing.xl) / (CoverMetric.tileMinimum + Spacing.xl)))
        return Array(repeating: GridItem(.flexible(), spacing: Spacing.xl, alignment: .top), count: count)
    }

    @ViewBuilder
    private func topResult(_ top: LibrarySearch.TopResult) -> some View {
        switch top {
        case .artist(let artist):
            hero(
                eyebrow: String(localized: "Artist"), title: artist.name, subtitle: albumCount(artist.albumCount),
                coverID: content.artistCovers.coverArt(artistKey: artist.id), isRound: true,
                open: { pages.open(.artist(artist.id)) },
                play: { PagePlayback.play(artistTrackIDs(artist.id), with: playback) }
            )
            .symbolContextMenu {
                collectionMenu { artistTrackIDs(artist.id) }
                Divider()
                Button("Show Artist", systemImage: TrackMenuIcon.artist) { pages.open(.artist(artist.id)) }
            }
        case .album(let album):
            hero(
                eyebrow: String(localized: "Album"),
                title: album.name.isEmpty ? String(localized: "Unknown Album") : album.name, subtitle: album.artist,
                coverID: album.coverArt,
                open: { pages.open(.album(album.id)) },
                play: { PagePlayback.play(playback.albumTrackIDs(album.id), with: playback) }
            )
            .symbolContextMenu {
                collectionMenu { playback.albumTrackIDs(album.id) }
                Divider()
                Button("Show Artist", systemImage: TrackMenuIcon.artist) { pages.open(.artist(album.artistKey)) }
            }
        case .track(let track):
            hero(
                eyebrow: String(localized: "Song"), title: track.title, subtitle: track.artist, coverID: track.coverArt,
                open: { play(track.id) }, play: { play(track.id) }
            )
            .symbolContextMenu {
                PageTrackMenu(rows: [track], session: session, pages: pages) { play(track.id) }
            }
        case .playlist(let playlist):
            let ids = playlists.tracks(of: playlist.id)
            let mosaic = PlaylistArtwork.coverIDs(of: content.rows(for: ids))
            hero(
                eyebrow: String(localized: "Playlist"), title: playlist.name, subtitle: songCount(ids.count),
                coverID: mosaic.first, mosaicIDs: mosaic,
                open: { openPlaylist(playlist.id) }, play: { PagePlayback.play(ids, with: playback) }
            )
            .symbolContextMenu { collectionMenu { ids } }
        }
    }

    private func hero(
        eyebrow: String, title: String, subtitle: String, coverID: String?, isRound: Bool = false,
        mosaicIDs: [String] = [], open: @escaping () -> Void, play: @escaping () -> Void
    ) -> some View {
        Button(action: open) {
            CoverHeroCard(
                eyebrow: eyebrow, title: title, subtitle: subtitle, coverID: coverID, isRound: isRound,
                mosaicIDs: mosaicIDs, covers: session.covers
            )
        }
        .buttonStyle(.plain)
        .overlay(alignment: .trailing) {
            CoverPlayButton(String(localized: "Play \(title)"), diameter: CoverPlayButton.large, action: play)
                .padding(.trailing, Spacing.xl)
                .help(Text("Play \(title)"))
        }
    }

    private func songRows(_ rows: [TrackRow]) -> some View {
        ForEach(rows) { row in
            let isCurrent = playback.track?.id == row.id
            SearchSongRow(track: row, covers: session.covers, isCurrent: isCurrent, isPlaying: playback.isPlaying) {
                if isCurrent { playback.togglePlayPause() } else { play(row.id) }
            }
            .tag(row.id)
        }
    }

    private func trackMenu(_ list: some View) -> some View {
        list
            .contextMenu(forSelectionType: TrackRow.ID.self) { ids in
                PageTrackMenu(rows: found.tracks.filter { ids.contains($0.id) }, session: session, pages: pages) { play(ids) }
            } primaryAction: { ids in
                play(ids)
            }
    }

    private func play(_ id: TrackRow.ID) {
        let all = found.tracks.map(\.id)
        playback.play(trackIDs: all, startAt: all.firstIndex(of: id) ?? 0)
    }

    private func play(_ ids: Set<TrackRow.ID>) {
        let chosen = found.tracks.map(\.id).filter { ids.contains($0) }
        if chosen.count == 1 {
            play(chosen[0])
        } else if !chosen.isEmpty {
            playback.play(trackIDs: chosen, startAt: 0)
        }
    }

    private func artistTile(_ artist: LibrarySearch.Artist) -> some View {
        Button {
            pages.open(.artist(artist.id))
        } label: {
            VStack(spacing: Spacing.s) {
                ArtistImage(id: content.artistCovers.coverArt(artistKey: artist.id), size: .grid, covers: session.covers)
                    .elevation(.tile)
                VStack(spacing: Spacing.xxs) {
                    Text(verbatim: artist.name)
                        .font(.callout.weight(.semibold))
                    Text(albumCount(artist.albumCount))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: artist.name))
        .symbolContextMenu {
            collectionMenu { artistTrackIDs(artist.id) }
            Divider()
            Button("Show Artist", systemImage: TrackMenuIcon.artist) { pages.open(.artist(artist.id)) }
        }
    }

    private var foundPlaylists: [PlaylistsModel.Summary] {
        let byID = Dictionary(playlists.all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return found.playlists.compactMap { byID[$0.id] }
    }

    private func playlistCard(_ playlist: PlaylistsModel.Summary) -> some View {
        let ids = playlists.tracks(of: playlist.id)
        return PlaylistCard(
            name: playlist.name,
            detail: songCount(ids.count),
            coverIDs: PlaylistArtwork.coverIDs(of: content.rows(for: ids)),
            isReadOnly: playlist.isReadOnly,
            isKept: session.downloads.isKept(playlist: playlist.id),
            covers: session.covers,
            open: { openPlaylist(playlist.id) },
            play: ids.isEmpty ? nil : { playback.play(trackIDs: ids, startAt: 0) }
        )
        .symbolContextMenu { collectionMenu { ids } }
    }

    @ViewBuilder
    private func collectionMenu(_ ids: @escaping () -> [String]) -> some View {
        Button("Play", systemImage: TrackMenuIcon.play) { PagePlayback.play(ids(), with: playback) }
        Button("Shuffle", systemImage: "shuffle") { PagePlayback.shuffle(ids(), with: playback) }
        Button("Play Next", systemImage: TrackMenuIcon.playNext) { playback.playNext(ids()) }
        Button("Add to Up Next", systemImage: TrackMenuIcon.enqueue) { playback.enqueue(ids()) }
    }

    private func artistTrackIDs(_ key: String) -> [String] {
        guard let artist = Discography.artist(key: key, albums: content.albums, tracks: content.tracks) else { return [] }
        let albums = Discography.albums(of: artist, albums: content.albums, tracks: content.tracks).all
        return Discography.tracks(of: artist, albums: albums, tracks: content.tracks).map(\.id)
    }

    private func openPlaylist(_ id: String) {
        leave()
        playlists.selection = .playlist(id)
    }

    private func reveal(_ wanted: BrowserSelection) {
        leave()
        playlists.reveal = wanted
        playlists.selection = .music
    }

    private func albumCount(_ count: Int) -> String {
        count == 1 ? String(localized: "1 album") : String(localized: "\(count.formatted()) albums")
    }

    private func songCount(_ count: Int) -> String {
        Formats.count(count, one: String(localized: "song"), many: String(localized: "songs"))
    }

    private static let songLimit = 6
    private static let minimumColumns = 2
    private static let debounce = Duration.milliseconds(150)
}

private struct SearchSongRow: View {
    let track: TrackRow
    let covers: CoverArtCache
    let isCurrent: Bool
    let isPlaying: Bool
    let play: () -> Void

    @State private var isHovering = false
    @Environment(\.backgroundProminence) private var backgroundProminence

    private var isTinted: Bool { isCurrent && backgroundProminence != .increased }

    var body: some View {
        HStack(spacing: Spacing.m) {
            artwork
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: track.title)
                    .fontWeight(isCurrent ? .semibold : .medium)
                    .foregroundStyle(isTinted ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                Text(verbatim: track.artist)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: track.album)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: Self.albumWidth, alignment: .leading)
            Text(Formats.trackTime(seconds: track.duration))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: Self.timeWidth, alignment: .trailing)
        }
        .padding(.vertical, Spacing.xxs)
        .onHover { isHovering = $0 }
    }

    private var artwork: some View {
        CoverView(id: track.coverArt, size: .thumbnail, covers: covers)
            .frame(width: CoverMetric.row, height: CoverMetric.row)
            .overlay {
                if isHovering || isCurrent {
                    Button(action: play) {
                        Image(systemName: symbol)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(.black.opacity(Self.shade))
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isCurrent && isPlaying ? Text("Pause") : Text("Play \(track.title)"))
                }
            }
            .clipShape(.rect(cornerRadius: Radius.thumbnail, style: .continuous))
    }

    private var symbol: String {
        guard isCurrent else { return "play.fill" }
        if isHovering { return isPlaying ? "pause.fill" : "play.fill" }
        return isPlaying ? "speaker.wave.2.fill" : "speaker.fill"
    }

    private static let albumWidth: CGFloat = 240
    private static let timeWidth: CGFloat = 52
    private static let shade = 0.4
}
#endif
