#if os(macOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI
import Tokens

/// One artist: name, counts and playback beside the most played songs, then the albums newest first,
/// with compilations and guest appearances apart from the artist's own albums.
struct ArtistPageView: View {
    /// Key of the album artist (`AlbumRow.artistKey`).
    let artistKey: String
    let session: AppModel.Session
    let pages: LibraryPageStack

    @State private var page = Page()

    nonisolated struct Page: Sendable {
        var artist: ArtistIdentity?
        var albums = ArtistAlbums()
        /// Everything by the artist, album by album as shown.
        var trackIDs: [String] = []
        /// The ten most played songs.
        var top: [TrackRow] = []
        var isReady = false
    }

    /// Everything the page depends on.
    private struct Inputs: Hashable {
        var revision: Int
        var artistKey: String
    }

    private static let columns = [
        GridItem(.adaptive(minimum: CoverMetric.tileMinimum, maximum: CoverMetric.tileMaximum), spacing: Spacing.xl, alignment: .top)
    ]
    private static let headerWidth: CGFloat = 280

    private var playback: Playback { session.playback }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xxl) {
                HStack(alignment: .top, spacing: Spacing.xxl) {
                    header
                        .frame(width: Self.headerWidth, alignment: .leading)
                    if !page.top.isEmpty {
                        mostPlayed
                    }
                }
                if !page.albums.own.isEmpty {
                    albumGrid(Text("Albums"), page.albums.own)
                }
                if !page.albums.appearances.isEmpty {
                    albumGrid(Text("Compilations & Appearances"), page.albums.appearances)
                }
            }
            .padding(Spacing.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .overlay {
            if page.isReady, page.artist == nil {
                ContentUnavailableView("Artist Not Found", systemImage: "music.mic")
            }
        }
        .task(id: Inputs(revision: session.content.revision, artistKey: artistKey)) {
            guard session.content.isLoaded else { return }
            let loaded = await Self.load(artistKey: artistKey, albums: session.content.albums, tracks: session.content.tracks)
            guard !Task.isCancelled else { return }
            page = loaded
        }
    }

    // MARK: - Header

    private var name: String {
        let name = page.artist?.name ?? ""
        return name.isEmpty ? String(localized: "Unknown Artist") : name
    }

    /// "4 albums, 52 songs"
    private var counts: String {
        let albumCount = page.albums.own.count + page.albums.appearances.count
        let songCount = page.trackIDs.count
        let albums = albumCount == 1 ? String(localized: "1 album") : String(localized: "\(albumCount.formatted()) albums")
        let songs = songCount == 1 ? String(localized: "1 song") : String(localized: "\(songCount.formatted()) songs")
        return albums + ", " + songs
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(name)
                .font(.largeTitle.weight(.bold))
                .lineLimit(3)
            if page.isReady {
                Text(counts)
                    .foregroundStyle(.secondary)
            }
            PlayShuffleButtons(
                play: { PagePlayback.play(page.trackIDs, with: playback) },
                shuffle: { PagePlayback.shuffle(page.trackIDs, with: playback) }
            )
            .padding(.top, Spacing.s)
            .disabled(page.trackIDs.isEmpty)
        }
    }

    // MARK: - Most played

    private var mostPlayed: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Most Played")
                .font(.title3.weight(.semibold))
                .padding(.bottom, Spacing.xs)
            ForEach(page.top) { track in
                TrackLabel(track: track, covers: session.covers, isCurrent: playback.track?.id == track.id)
                    .padding(.vertical, Spacing.xxs)
                    .onTapGesture(count: 2) { playTop(from: track.id) }
                    .contextMenu {
                        PageTrackMenu(rows: [track], session: session, pages: pages) { playTop(from: track.id) }
                    }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The most played songs from this one on.
    private func playTop(from id: String) {
        let ids = page.top.map { $0.id }
        guard let index = ids.firstIndex(of: id) else { return }
        playback.play(trackIDs: ids, startAt: index)
    }

    // MARK: - Albums

    private func albumGrid(_ title: Text, _ albums: [AlbumRow]) -> some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            title
                .font(.title3.weight(.semibold))
            LazyVGrid(columns: Self.columns, alignment: .leading, spacing: Spacing.xl) {
                ForEach(albums) { album in
                    AlbumTileButton(album: album, session: session, pages: pages)
                }
            }
        }
    }

    @concurrent
    private nonisolated static func load(artistKey: String, albums: [AlbumRow], tracks: [TrackRow]) async -> Page {
        guard let artist = Discography.artist(key: artistKey, albums: albums, tracks: tracks) else {
            return Page(isReady: true)
        }
        let split = Discography.albums(of: artist, albums: albums, tracks: tracks)
        let all = Discography.tracks(of: artist, albums: split.all, tracks: tracks)
        let top = Discography.topTracks(of: artist, in: tracks, limit: 10)
        return Page(artist: artist, albums: split, trackIDs: all.map { $0.id }, top: top, isReady: true)
    }
}
#endif
