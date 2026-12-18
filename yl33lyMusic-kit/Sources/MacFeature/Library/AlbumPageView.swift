#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct AlbumPageView: View {
    let albumID: String
    let session: AppModel.Session
    let pages: LibraryPageStack

    @State private var page = Page()
    @State private var selection = Set<TrackRow.ID>()

    nonisolated struct Page: Sendable {
        var id: String?
        var album: AlbumRow?
        var discs: [AlbumDisc] = []
        var tracks: [TrackRow] = []
        var more: [AlbumRow] = []
        var duration = 0
        var hasGuests = false
        var isReady = false
    }

    private struct Inputs: Hashable {
        var revision: Int
        var albumID: String
    }

    private static let coverSide: CGFloat = 232
    private static let cardRadius: CGFloat = 24
    private static let backdropBlur: CGFloat = 50
    private static let backdropSaturation = 1.3
    private static let scrimOpacity = 0.35
    private static let linkOpacity = 0.85
    private static let ringOpacity = 0.12
    private static let buttonsWidth: CGFloat = 280
    private static let skeletonRows = 10
    private static let summaryPlaceholder = "00 songs, 00 minutes"

    private var playback: Playback { session.playback }

    var body: some View {
        List(selection: $selection) {
            header
            if page.isReady {
                ForEach(page.discs) { disc in
                    discSection(disc)
                }
            } else {
                skeletonSection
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
            if page.id != albumID {
                page = Page(id: albumID, album: session.content.albums.first { $0.id == albumID })
            }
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

    private var details: String {
        var parts: [String] = []
        if let album = page.album {
            if album.year > 0 { parts.append(String(album.year)) }
            if !album.genres.isEmpty { parts.append(album.genres.joined(separator: ", ")) }
        }
        return parts.joined(separator: " · ")
    }

    private var summary: String {
        let count = page.tracks.count
        let songs = count == 1 ? String(localized: "1 song") : String(localized: "\(count.formatted()) songs")
        return songs + ", " + Formats.totalDuration(seconds: page.duration)
    }

    private var isPlaceholder: Bool {
        !page.isReady && page.album == nil
    }

    private var coverID: String? {
        page.album?.coverArt ?? page.tracks.first?.coverArt
    }

    private var header: some View {
        HStack(alignment: .center, spacing: Spacing.xxl) {
            Group {
                if isPlaceholder {
                    RoundedRectangle(cornerRadius: Radius.artwork).fill(.quaternary)
                } else {
                    CoverView(id: coverID, size: .large, covers: session.covers)
                        .clipShape(.rect(cornerRadius: Radius.artwork))
                        .overlay {
                            RoundedRectangle(cornerRadius: Radius.artwork)
                                .strokeBorder(.white.opacity(Self.ringOpacity), lineWidth: Stroke.hairline)
                        }
                        .elevation(.artwork)
                }
            }
            .frame(width: Self.coverSide, height: Self.coverSide)
            headerText
                .redacted(reason: isPlaceholder ? .placeholder : [])
            Spacer(minLength: 0)
        }
        .skeletonShimmer(isActive: isPlaceholder)
        .padding(Spacing.xxl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { backdrop }
        .clipShape(.rect(cornerRadius: Self.cardRadius, style: .continuous))
        .environment(\.colorScheme, .dark)
        .padding(.top, Spacing.s)
        .padding(.bottom, Spacing.l)
        .listRowSeparator(.hidden)
    }

    private var backdrop: some View {
        ZStack {
            Color(white: 0.14)
            if !isPlaceholder {
                CoverView(id: coverID, size: .grid, covers: session.covers)
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .saturation(Self.backdropSaturation)
                    .blur(radius: Self.backdropBlur, opaque: true)
                    .clipped()
            }
            Color.black.opacity(Self.scrimOpacity)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var headerText: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(title)
                .font(.largeTitle.weight(.bold))
                .lineLimit(2)
            artistLink
            Text(page.isReady ? [details, summary].filter { !$0.isEmpty }.joined(separator: " · ") : Self.summaryPlaceholder)
                .font(.callout.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.top, Spacing.xxs)
                .redacted(reason: page.isReady ? [] : .placeholder)
            PlayShuffleButtons(
                emphasis: .neutral,
                play: { PagePlayback.play(page.tracks.map { $0.id }, with: playback) },
                shuffle: { PagePlayback.shuffle(page.tracks.map { $0.id }, with: playback) }
            )
            .frame(width: Self.buttonsWidth)
            .padding(.top, Spacing.s)
            .disabled(page.tracks.isEmpty)
        }
    }

    @ViewBuilder
    private var artistLink: some View {
        let artists = page.album?.linkedArtists(in: page.tracks) ?? []
        if artists.count > 1 {
            HStack(spacing: 0) {
                ForEach(Array(artists.enumerated()), id: \.element.key) { index, artist in
                    if index > 0 {
                        Text(verbatim: artists.nameSeparator)
                            .foregroundStyle(.secondary)
                    }
                    Button(artist.name) { pages.open(.artist(artist.key)) }
                        .buttonStyle(.link(.white.opacity(Self.linkOpacity)))
                        .help("Show Artist")
                }
            }
            .font(.title2)
        } else if let artistKey {
            Button {
                pages.open(.artist(artistKey))
            } label: {
                Text(artistName)
                    .font(.title2)
            }
            .buttonStyle(.link(.white.opacity(Self.linkOpacity)))
            .help("Show Artist")
        } else {
            Text(artistName)
                .font(.title2)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Songs

    private var skeletonSection: some View {
        Section {
            ForEach(0..<Self.skeletonRows, id: \.self) { index in
                AlbumPageSkeletonRow(index: index)
            }
        }
        .skeletonShimmer()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Loading Library…"))
    }

    private func discSection(_ disc: AlbumDisc) -> some View {
        Section {
            ForEach(disc.tracks) { track in
                AlbumPageTrackRow(
                    track: track, showsArtistColumn: page.hasGuests,
                    isCurrent: playback.track?.id == track.id, isPlaying: playback.isPlaying,
                    content: session.content
                ) { key in
                    pages.open(.artist(key))
                }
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

    private func play(_ ids: Set<TrackRow.ID>) {
        let all = page.tracks.map { $0.id }
        let chosen = all.filter { ids.contains($0) }
        if chosen.count == 1, let index = all.firstIndex(of: chosen[0]) {
            playback.play(trackIDs: all, startAt: index)
        } else if !chosen.isEmpty {
            playback.play(trackIDs: chosen, startAt: 0)
        }
    }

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
        let hasGuests = ordered.contains(where: \.hasGuestArtists)
        return Page(
            id: albumID, album: album, discs: discs, tracks: ordered, more: more, duration: duration,
            hasGuests: hasGuests, isReady: true
        )
    }
}

private enum AlbumPageRowMetric {
    static let numberWidth: CGFloat = 28
    static let timeWidth: CGFloat = 52
    static let artistWidth: CGFloat = 200
}

private struct AlbumPageSkeletonRow: View {
    let index: Int

    var body: some View {
        HStack(spacing: Spacing.m) {
            Text(verbatim: "00")
                .frame(width: AlbumPageRowMetric.numberWidth, alignment: .trailing)
            Text(verbatim: Self.titles[index % Self.titles.count])
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: "0:00")
                .frame(width: AlbumPageRowMetric.timeWidth, alignment: .trailing)
        }
        .lineLimit(1)
        .padding(.vertical, Spacing.xxs)
        .redacted(reason: .placeholder)
        .listRowSeparator(.hidden)
    }

    private static let titles = ["Opening Song", "A Much Longer Song Title", "Interlude", "Single", "Title Track Here", "Outro", "Another Song", "Short", "Track With a Feature", "Closing Song"]
}

private struct AlbumPageTrackRow: View {
    let track: TrackRow
    let showsArtistColumn: Bool
    let isCurrent: Bool
    let isPlaying: Bool
    let content: LibraryContent
    let openArtist: (String) -> Void

    @Environment(\.undoManager) private var undoManager

    var body: some View {
        HStack(spacing: Spacing.m) {
            number
                .frame(width: AlbumPageRowMetric.numberWidth, alignment: .trailing)
            Text(track.title)
                .fontWeight(isCurrent ? .semibold : .regular)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if showsArtistColumn {
                Group {
                    if track.hasGuestArtists {
                        ArtistLinks(track.artistCredits) { openArtist($0.key) }
                    } else {
                        Text(verbatim: "")
                    }
                }
                .foregroundStyle(.secondary)
                .frame(width: AlbumPageRowMetric.artistWidth, alignment: .leading)
            }
            FavoriteButton(isStarred: track.isStarred) { content.setStarred($0, for: [track.id], undoManager: undoManager) }
            RatingView(rating: track.rating) { content.setRating($0, for: [track.id], undoManager: undoManager) }
            Text(Formats.trackTime(seconds: track.duration))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: AlbumPageRowMetric.timeWidth, alignment: .trailing)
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

