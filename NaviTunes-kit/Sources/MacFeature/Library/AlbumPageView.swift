#if os(macOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI
import Tokens

/// One album: the cover with the details beside it, the songs by disc below, more by the artist at the end.
struct AlbumPageView: View {
    let albumID: String
    let session: AppModel.Session
    let pages: LibraryPageStack

    @State private var page = Page()
    @State private var selection = Set<TrackRow.ID>()

    nonisolated struct Page: Sendable {
        var album: AlbumRow?
        var discs: [AlbumDisc] = []
        /// All songs in album order.
        var tracks: [TrackRow] = []
        var more: [AlbumRow] = []
        var duration = 0
        /// Some songs are by someone other than the album artist: the list gets an artist column.
        var hasGuests = false
        var isReady = false
    }

    /// Everything the page depends on.
    private struct Inputs: Hashable {
        var revision: Int
        var albumID: String
    }

    private static let coverSide: CGFloat = 232

    private var playback: Playback { session.playback }

    var body: some View {
        List(selection: $selection) {
            header
            ForEach(page.discs) { disc in
                discSection(disc)
            }
            if !page.more.isEmpty {
                moreSection
            }
        }
        .listStyle(.inset)
        .contextMenu(forSelectionType: TrackRow.ID.self) { ids in
            PageTrackMenu(rows: rows(ids), session: session, pages: pages) { play(ids) }
        } primaryAction: { ids in
            play(ids)
        }
        .overlay {
            if page.isReady, page.album == nil, page.tracks.isEmpty {
                ContentUnavailableView("Album Not Found", systemImage: "square.stack")
            }
        }
        .task(id: Inputs(revision: session.content.revision, albumID: albumID)) {
            guard session.content.isLoaded else { return }
            let loaded = await Self.load(albumID: albumID, albums: session.content.albums, tracks: session.content.tracks)
            guard !Task.isCancelled else { return }
            page = loaded
        }
        .focusedSceneValue(\.trackMenu, menuContext)
    }

    // MARK: - Header

    private var title: String {
        let name = page.album?.name ?? page.tracks.first?.album ?? ""
        return name.isEmpty ? String(localized: "Unknown Album") : name
    }

    private var artistName: String {
        let name = page.album?.artist ?? page.tracks.first?.albumArtist ?? ""
        return name.isEmpty ? String(localized: "Unknown Artist") : name
    }

    private var artistKey: String? {
        page.album?.artistKey ?? page.tracks.first?.albumArtistKey
    }

    /// "2019 · Rock, Indie"
    private var details: String {
        var parts: [String] = []
        if let album = page.album {
            if album.year > 0 { parts.append(String(album.year)) }
            if !album.genres.isEmpty { parts.append(album.genres.joined(separator: ", ")) }
        }
        return parts.joined(separator: " · ")
    }

    /// "12 songs, 48 minutes"
    private var summary: String {
        let count = page.tracks.count
        let songs = count == 1 ? String(localized: "1 song") : String(localized: "\(count.formatted()) songs")
        return songs + ", " + Formats.totalDuration(seconds: page.duration)
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: Spacing.xl) {
            CoverView(id: page.album?.coverArt ?? page.tracks.first?.coverArt, size: .large, covers: session.covers)
                .frame(width: Self.coverSide, height: Self.coverSide)
                .clipShape(.rect(cornerRadius: Radius.artwork))
                .elevation(.artwork)
            headerText
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, Spacing.xl)
        .listRowSeparator(.hidden)
    }

    private var headerText: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(title)
                .font(.largeTitle.weight(.bold))
                .lineLimit(2)
            artistLink
            if !details.isEmpty {
                Text(details)
                    .foregroundStyle(.secondary)
            }
            if page.isReady {
                Text(summary)
                    .foregroundStyle(.secondary)
            }
            PlayShuffleButtons(
                play: { PagePlayback.play(page.tracks.map { $0.id }, with: playback) },
                shuffle: { PagePlayback.shuffle(page.tracks.map { $0.id }, with: playback) }
            )
            .frame(maxWidth: 300)
            .padding(.top, Spacing.s)
            .disabled(page.tracks.isEmpty)
        }
    }

    @ViewBuilder
    private var artistLink: some View {
        if let artistKey {
            Button {
                pages.open(.artist(artistKey))
            } label: {
                Text(artistName)
                    .font(.title2)
            }
            .buttonStyle(.link)
            .help("Show Artist")
        } else {
            Text(artistName)
                .font(.title2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Songs

    private func discSection(_ disc: AlbumDisc) -> some View {
        Section {
            ForEach(disc.tracks) { track in
                AlbumPageTrackRow(
                    track: track, showsArtistColumn: page.hasGuests,
                    isCurrent: playback.track?.id == track.id, isPlaying: playback.isPlaying,
                    content: session.content
                )
                .tag(track.id)
            }
        } header: {
            if page.discs.count > 1 {
                Text("Disc \(disc.number)")
            }
        }
    }

    private var moreSection: some View {
        Section {
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: Spacing.l) {
                    ForEach(page.more) { album in
                        AlbumTileButton(album: album, session: session, pages: pages)
                            .frame(width: CoverMetric.shelf)
                    }
                }
                .padding(.vertical, Spacing.s)
                .padding(.horizontal, Spacing.xs)
            }
            .listRowSeparator(.hidden)
        } header: {
            Text("More by \(artistName)")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
                .padding(.top, Spacing.l)
        }
    }

    // MARK: - Playback and menus

    private func rows(_ ids: Set<TrackRow.ID>) -> [TrackRow] {
        page.tracks.filter { ids.contains($0.id) }
    }

    /// One song plays the album from there, like a double-click in the song list; several play only themselves.
    private func play(_ ids: Set<TrackRow.ID>) {
        let all = page.tracks.map { $0.id }
        let chosen = all.filter { ids.contains($0) }
        if chosen.count == 1, let index = all.firstIndex(of: chosen[0]) {
            playback.play(trackIDs: all, startAt: index)
        } else if !chosen.isEmpty {
            playback.play(trackIDs: chosen, startAt: 0)
        }
    }

    /// The Song menu works on the selection here as in the song list.
    private var menuContext: TrackMenuContext {
        TrackMenuContext(
            ids: selection, ordered: { page.tracks.map { $0.id }.filter { selection.contains($0) } },
            content: session.content, playlists: session.playlists, reveal: { reveal($0) },
            playback: playback, play: { play(selection) }
        )
    }

    private func reveal(_ wanted: BrowserSelection) {
        session.playlists.reveal = wanted
        session.playlists.selection = .music
    }

    @concurrent
    private nonisolated static func load(albumID: String, albums: [AlbumRow], tracks: [TrackRow]) async -> Page {
        let album = albums.first { $0.id == albumID }
        let discs = Discography.discs(albumID: albumID, in: tracks)
        let ordered = discs.flatMap { $0.tracks }
        let more = album.map { Discography.moreAlbums(like: $0, in: albums) } ?? []
        let duration = ordered.reduce(0) { $0 + $1.duration }
        let hasGuests = ordered.contains { !$0.artist.isEmpty && $0.artist != $0.albumArtist }
        return Page(
            album: album, discs: discs, tracks: ordered, more: more, duration: duration,
            hasGuests: hasGuests, isReady: true
        )
    }
}

/// A song on the album page: number, title, artist if it differs from the album artist, favorite, rating, time.
private struct AlbumPageTrackRow: View {
    let track: TrackRow
    let showsArtistColumn: Bool
    let isCurrent: Bool
    let isPlaying: Bool
    let content: LibraryContent

    @Environment(\.undoManager) private var undoManager

    var body: some View {
        HStack(spacing: Spacing.m) {
            number
                .frame(width: 28, alignment: .trailing)
            Text(track.title)
                .fontWeight(isCurrent ? .semibold : .regular)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if showsArtistColumn {
                Text(track.artist == track.albumArtist ? "" : track.artist)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .frame(width: 200, alignment: .leading)
            }
            FavoriteButton(isStarred: track.isStarred) { content.setStarred($0, for: [track.id], undoManager: undoManager) }
            RatingView(rating: track.rating) { content.setRating($0, for: [track.id], undoManager: undoManager) }
            Text(Formats.trackTime(seconds: track.duration))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .trailing)
        }
        .padding(.vertical, Spacing.xxs)
    }

    @ViewBuilder
    private var number: some View {
        if isCurrent {
            Image(systemName: isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                .foregroundStyle(.tint)
                .accessibilityLabel(isPlaying ? String(localized: "Now Playing") : String(localized: "Paused"))
        } else {
            Text(track.trackNumber > 0 ? String(track.trackNumber) : "")
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}
#endif
