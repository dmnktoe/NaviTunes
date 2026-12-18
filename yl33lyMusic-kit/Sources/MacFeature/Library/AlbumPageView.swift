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

    @State private var page = Page()
    @State private var selection = Set<TrackRow.ID>()
    @State private var coverAccent: CoverAccent?
    @State private var release: Album?
    @AppStorage(SettingsKey.showMissingAlbumTracks, store: AppProfile.defaults) private var showMissingAlbumTracks = false
    @State private var releaseTracks: [ReleaseTrack] = []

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
    private static let buttonsWidth: CGFloat = 280
    private static let titleTracking: CGFloat = -0.4
    private static let avatarSide: CGFloat = 24

    private static let skeletonRows = 10
    private static let summaryPlaceholder = "00 songs, 00 minutes"

    private var playback: Playback { session.playback }

    var body: some View {
        List(selection: $selection) {
            header
            if page.isReady, !page.tracks.isEmpty {
                AlbumPageColumnHeader(showsArtistColumn: page.hasGuests)
            }
            if page.isReady, release?.musicBrainzID.flatMap(UUID.init(uuidString:)) != nil {
                Toggle("Show Missing Album Tracks", isOn: $showMissingAlbumTracks)
                    .toggleStyle(.switch)
                    .selectionDisabled()
            }
            if page.isReady {
                let missing = missingTracks
                let numbers = Set(page.discs.map(\.number)).union(missing.map(\.disc)).sorted()
                ForEach(numbers, id: \.self) { number in
                    discSection(number, missing: missing.filter { $0.disc == number }, showsDisc: numbers.count > 1)
                }
            } else {
                skeletonSection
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

    private func discSection(_ number: Int, missing: [ReleaseTrack], showsDisc: Bool) -> some View {
        let local = page.discs.first { $0.number == number }?.tracks ?? []
        return Section {
            ForEach(local) { track in
                ForEach(missing.filter { candidate in
                    candidate.position < track.trackNumber &&
                    !local.contains { $0.trackNumber < track.trackNumber && $0.trackNumber > candidate.position }
                }) { missingTrackRow($0) }
                AlbumPageTrackRow(
                    track: track, showsArtistColumn: page.hasGuests,
                    isCurrent: playback.track?.id == track.id, isPlaying: playback.isPlaying,
                    isSelected: selection.contains(track.id), content: session.content
                ) { key in
                    pages.open(.artist(key))
                }
                .tag(track.id)
            }
            ForEach(missing.filter { $0.position > (local.last?.trackNumber ?? 0) }) {
                missingTrackRow($0)
            }
        } header: {
            if showsDisc { Text("Disc \(number)") }
        }
    }

    private func missingTrackRow(_ track: ReleaseTrack) -> some View {
        HStack(spacing: Spacing.m) {
            FavoriteButton(isStarred: false) { _ in }.hidden().accessibilityHidden(true)
            Text(track.number)
                .monospacedDigit()
                .frame(width: AlbumPageRowMetric.numberWidth, alignment: .trailing)
            Text(track.title)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Not in Your Library")
                .font(.caption)
        }
        .foregroundStyle(.secondary)
        .padding(.vertical, Spacing.xxs)
        .selectionDisabled()
        .disabled(true)
        .accessibilityElement(children: .combine)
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

private struct AlbumPageColumnHeader: View {
    let showsArtistColumn: Bool

    var body: some View {
        HStack(spacing: Spacing.m) {
            FavoriteButton(isStarred: false) { _ in }
                .hidden()
                .accessibilityHidden(true)
            Text(verbatim: "#")
                .frame(width: AlbumPageRowMetric.numberWidth, alignment: .trailing)
            Text("Title")
                .frame(maxWidth: .infinity, alignment: .leading)
            if showsArtistColumn {
                Text("Artist")
                    .frame(width: AlbumPageRowMetric.artistWidth, alignment: .leading)
            }
            RatingView(rating: 0) { _ in }
                .hidden()
                .accessibilityHidden(true)
            Image(systemName: "clock")
                .accessibilityLabel(Text("Duration"))
                .frame(width: AlbumPageRowMetric.timeWidth, alignment: .trailing)
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .listRowSeparator(.hidden, edges: .top)
        .listRowSeparator(.visible, edges: .bottom)
        .selectionDisabled()
    }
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
    let isSelected: Bool
    let content: LibraryContent
    let openArtist: (String) -> Void

    @Environment(\.undoManager) private var undoManager
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: Spacing.m) {
            FavoriteButton(isStarred: track.isStarred, isRowHovered: isHovered, isSelected: isSelected) {
                content.setStarred($0, for: [track.id], undoManager: undoManager)
            }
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
            RatingView(rating: track.rating) { content.setRating($0, for: [track.id], undoManager: undoManager) }
            Text(Formats.trackTime(seconds: track.duration))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: AlbumPageRowMetric.timeWidth, alignment: .trailing)
        }
        .padding(.vertical, Spacing.xxs)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .contentShape(.rect)
        .onHover { isHovered = $0 }
    }

    @ViewBuilder
    private var number: some View {
        if isCurrent {
            Image(systemName: isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                .foregroundStyle(isSelected ? AnyShapeStyle(Color.white) : AnyShapeStyle(.tint))
                .accessibilityLabel(isPlaying ? String(localized: "Now Playing") : String(localized: "Paused"))
        } else {
            Text(track.trackNumber > 0 ? String(track.trackNumber) : "")
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}
#endif

