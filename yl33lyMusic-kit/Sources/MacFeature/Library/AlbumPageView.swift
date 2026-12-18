#if os(macOS)
import DesignSystem
import LibraryStore
import NavidromeKit
import yl33lyMusicCore
import SwiftUI
import Tokens

struct AlbumPageView: View {
    let albumID: String
    let session: AppModel.Session
    let pages: LibraryPageStack

    @Environment(\.undoManager) private var undoManager
    @State private var page = Page()
    @State private var selection = Set<TrackRow.ID>()
    @State private var coverAccent: CoverAccent?
    @State private var release: Album?
    @AppStorage(SettingsKey.showMissingAlbumTracks, store: AppProfile.defaults) private var showMissingAlbumTracks = false
    @State private var releaseTracks: [ReleaseTrack] = []

    nonisolated struct Page: Sendable {
        var id: String?
        var album: AlbumRow?
        var tracks: [TrackRow] = []
        var more: [AlbumRow] = []
        var duration = 0
        var isReady = false
    }

    private struct Inputs: Hashable {
        var revision: Int
        var albumID: String
    }

    private static let coverSide: CGFloat = 232
    private static let buttonsWidth: CGFloat = 280
    private static let titleTracking: CGFloat = -0.4
    private static let avatarSide: CGFloat = 24

    private static let skeletonRows = 10
    private static let summaryPlaceholder = "00 songs, 00 minutes"

    private var playback: Playback { session.playback }

    var body: some View {
        List {
            header
            if page.isReady, release?.musicBrainzID.flatMap(UUID.init(uuidString:)) != nil {
                Toggle("Show Missing Album Tracks", isOn: $showMissingAlbumTracks)
                    .toggleStyle(.switch)
                    .selectionDisabled()
            }
            if !page.isReady {
                skeletonSection
            } else if !page.tracks.isEmpty {
                trackTable
                    .listRowSeparator(.hidden)
            }
            if page.isReady, info.date != nil || info.copyright != nil {
                releaseFooter
            }
            if !page.more.isEmpty {
                moreSection
            }
        }
        .listStyle(.inset)
        .tint(accentColor)
        .task(id: albumID) {
            release = nil
            releaseTracks = []
            let album = try? await session.client.album(id: albumID).album
            guard !Task.isCancelled else { return }
            release = album
        }
        .task(id: showMissingAlbumTracks ? release?.musicBrainzID : nil) {
            releaseTracks = []
            guard showMissingAlbumTracks, let releaseID = release?.musicBrainzID else { return }
            let tracks = await MusicBrainz.tracks(releaseID: releaseID)
            guard !Task.isCancelled else { return }
            releaseTracks = tracks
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
        .trackMenuContext(menuContext)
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

    private var info: ReleaseInfo {
        ReleaseInfo(release: release, album: page.album)
    }

    private var kicker: String {
        var parts = [info.kind.title]
        if let genres = page.album?.genres, !genres.isEmpty { parts.append(genres.joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }

    private var details: String {
        var parts: [String] = []
        if let year = info.year { parts.append(String(year)) }
        if page.isReady, !page.tracks.isEmpty { parts.append(summary) }
        return parts.joined(separator: " · ")
    }

    private var artistCoverID: String? {
        artistKey.flatMap { session.content.artistCovers.coverArt(artistKey: $0) }
    }

    private var coverID: String? {
        page.album?.coverArt ?? page.tracks.first?.coverArt
    }

    private var accentColor: Color {
        switch coverAccent {
        case .color(let color): color
        case .monochrome, nil: Color.primary
        }
    }

    private var summary: String {
        let count = page.tracks.count
        let songs = count == 1 ? String(localized: "1 song") : String(localized: "\(count.formatted()) songs")
        return songs + ", " + Formats.totalDuration(seconds: page.duration)
    }

    private var isPlaceholder: Bool {
        !page.isReady && page.album == nil
    }

    private var header: some View {
        HStack(alignment: .bottom, spacing: Spacing.xxl) {
            Group {
                if isPlaceholder {
                    RoundedRectangle(cornerRadius: Radius.artwork).fill(.quaternary)
                } else {
                    CoverView(id: coverID, size: .large, covers: session.covers)
                        .clipShape(.rect(cornerRadius: Radius.artwork))
                        .elevation(.artwork)
                }
            }
            .frame(width: Self.coverSide, height: Self.coverSide)
            headerText
                .redacted(reason: isPlaceholder ? .placeholder : [])
            Spacer(minLength: 0)
        }
        .skeletonShimmer(isActive: isPlaceholder)
        .padding(.horizontal, Spacing.s)
        .padding(.top, Spacing.xl)
        .padding(.bottom, Spacing.xxl)
        .tint(accentColor)
        .animation(Motion.standard, value: coverAccent)
        .task(id: coverID) {
            coverAccent = nil
            guard let coverID, let image = try? await session.covers.image(id: coverID, size: .large) else { return }
            let accent = await CoverAccent.extract(from: image)
            guard !Task.isCancelled else { return }
            coverAccent = accent
        }
        .listRowSeparator(.hidden)
    }

    private var releaseFooter: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            if let date = info.date {
                Text(date)
            }
            if let copyright = info.copyright {
                Text(verbatim: copyright)
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .textSelection(.enabled)
        .padding(.horizontal, Spacing.s)
        .padding(.top, Spacing.m)
        .listRowSeparator(.hidden)
        .selectionDisabled()
    }

    private var headerText: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text(kicker)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.largeTitle.weight(.bold))
                .tracking(Self.titleTracking)
                .lineLimit(2)
                .textSelection(.enabled)
            HStack(spacing: Spacing.s) {
                if artistCoverID != nil {
                    ArtistImage(id: artistCoverID, size: .thumbnail, covers: session.covers)
                        .frame(width: Self.avatarSide, height: Self.avatarSide)
                }
                artistLink
                if !details.isEmpty || !page.isReady {
                    Text(verbatim: "·")
                        .foregroundStyle(.tertiary)
                    Text(page.isReady ? details : Self.summaryPlaceholder)
                        .foregroundStyle(.secondary)
                        .redacted(reason: page.isReady ? [] : .placeholder)
                }
            }
            .font(.title3)
            .lineLimit(1)
            .padding(.top, Spacing.xxs)
            PlayShuffleButtons(
                emphasis: .tinted(accentColor),
                play: { PagePlayback.play(page.tracks.map { $0.id }, with: playback) },
                shuffle: { PagePlayback.shuffle(page.tracks.map { $0.id }, with: playback) }
            )
            .frame(width: Self.buttonsWidth)
            .padding(.top, Spacing.m)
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
                        .buttonStyle(.link(accentColor))
                        .help("Show Artist")
                }
            }
            .fontWeight(.semibold)
        } else if let artistKey {
            Button {
                pages.open(.artist(artistKey))
            } label: {
                Text(artistName)
                    .fontWeight(.semibold)
            }
            .buttonStyle(.link(accentColor))
            .help("Show Artist")
        } else {
            Text(artistName)
                .fontWeight(.semibold)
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

    private var missingTracks: [ReleaseTrack] {
        guard showMissingAlbumTracks, !page.tracks.isEmpty, releaseTracks.count > page.tracks.count else { return [] }
        let positions = Dictionary(grouping: releaseTracks, by: \.id)
        var matched = Set<String>()
        for track in page.tracks {
            let position = "\(max(track.discNumber, 1)):\(track.trackNumber)"
            guard let candidates = positions[position], candidates.count == 1,
                  candidates[0].title.compare(track.title, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame,
                  matched.insert(position).inserted else { return [] }
        }
        guard positions.count == releaseTracks.count else { return [] }
        return releaseTracks.filter { !matched.contains($0.id) }.sorted { $0.position < $1.position }
    }

    private var trackTable: some View {
        TrackTable(
            rows: page.tracks, generation: session.content.revision, layout: 0,
            selection: $selection, sort: .constant(nil), content: session.content,
            playlists: session.playlists, onReveal: reveal,
            onRate: { value, id in session.content.setRating(value, for: [id], undoManager: undoManager) },
            onStar: { starred, id in session.content.setStarred(starred, for: [id], undoManager: undoManager) },
            nowPlaying: playback.track.map { NowPlayingMark(id: $0.id, isPlaying: playback.isPlaying) },
            actions: TrackTable.Actions(
                play: { playback.play(trackIDs: page.tracks.map(\.id), startAt: $0) },
                playOnly: { playback.play(trackIDs: $0, startAt: 0) },
                playNext: { playback.playNext($0) },
                enqueue: { playback.enqueue($0) },
                togglePlayPause: { playback.togglePlayPause() }
            ),
            downloads: session.downloads,
            albumDetail: .init(missing: missingTracks, showsArtist: page.tracks.contains(where: \.hasGuestArtists))
        )
        .id(albumID)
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
        return Page(
            id: albumID, album: album, tracks: ordered, more: more, duration: duration,
            isReady: true
        )
    }
}

private enum AlbumPageRowMetric {
    static let numberWidth: CGFloat = 28
    static let timeWidth: CGFloat = 52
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

#endif
