#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct GenrePageView: View {
    let genre: String
    let session: AppModel.Session

    @State private var summary = Summary()

    nonisolated struct Summary: Sendable {
        var coverArt: String?
        var albumCount = 0
        var trackIDs: [String] = []
        var duration = 0
        var isReady = false
    }

    private struct Inputs: Hashable {
        var revision: Int
        var genre: String
    }

    private static let coverSize: CGFloat = 132
    private static let titleSize: CGFloat = 40
    private static let buttonsWidth: CGFloat = 260

    private var playback: Playback { session.playback }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            TrackListView(
                content: session.content, playback: playback, playlists: session.playlists,
                filter: TrackFilter(genre: genre), section: .genres, onReveal: reveal
            )
        }
        .task(id: Inputs(revision: session.content.revision, genre: genre)) {
            guard session.content.isLoaded else { return }
            let loaded = await Self.load(genre: genre, albums: session.content.albums, tracks: session.content.tracks)
            guard !Task.isCancelled else { return }
            summary = loaded
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Spacing.xl) {
            CoverView(id: summary.coverArt, size: .grid, covers: session.covers)
                .frame(width: Self.coverSize, height: Self.coverSize)
                .clipShape(.rect(cornerRadius: Radius.tile, style: .continuous))
                .elevation(.tile)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Genre")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(verbatim: genre)
                    .font(.system(size: Self.titleSize, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .textSelection(.enabled)
                Text(summary.isReady ? counts : " ")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                PlayShuffleButtons(
                    emphasis: .neutral,
                    play: { PagePlayback.play(summary.trackIDs, with: playback) },
                    shuffle: { PagePlayback.shuffle(summary.trackIDs, with: playback) }
                )
                .frame(width: Self.buttonsWidth)
                .padding(.top, Spacing.s)
                .disabled(summary.trackIDs.isEmpty)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Spacing.xxl)
        .padding(.vertical, Spacing.xl)
    }

    private var counts: String {
        let count = summary.albumCount
        let albums = count == 1 ? String(localized: "1 album") : String(localized: "\(count.formatted()) albums")
        return [albums, Formats.songCount(summary.trackIDs.count), Formats.totalDuration(seconds: summary.duration)]
            .joined(separator: ", ")
    }

    private func reveal(_ selection: BrowserSelection) {
        session.playlists.reveal = selection
        session.playlists.selection = .music
    }

    nonisolated static func trackIDs(of genre: String, in tracks: [TrackRow]) -> [String] {
        TrackFilter(genre: genre).apply(to: tracks).sorted(using: TrackSort(.albumArtist)).map(\.id)
    }

    @concurrent
    private nonisolated static func load(genre: String, albums: [AlbumRow], tracks: [TrackRow]) async -> Summary {
        let albums = TrackFilter(genre: genre).apply(to: albums)
        let rows = TrackFilter(genre: genre).apply(to: tracks).sorted(using: TrackSort(.albumArtist))
        let cover = albums.max { $0.songCount < $1.songCount }?.coverArt
        return Summary(
            coverArt: cover, albumCount: albums.count, trackIDs: rows.map(\.id),
            duration: rows.reduce(0) { $0 + $1.duration }, isReady: true
        )
    }
}
#endif
