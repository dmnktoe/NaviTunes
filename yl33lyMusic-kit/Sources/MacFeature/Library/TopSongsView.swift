#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct TopSongsView: View {
    let session: AppModel.Session
    let smartLists: SmartLists
    let pages: LibraryPageStack

    @State private var visibleOrder: [String]?
    @State private var selection = Set<TrackRow.ID>()
    @AppStorage(SettingsKey.showPlaylistHeader, store: AppProfile.defaults) private var showsHeader = true

    private var playback: Playback { session.playback }

    var body: some View {
        let ranked = smartLists.trackIDs[.mostPlayed] ?? []
        // Detail pages cover the chart without removing it from the view hierarchy.
        let keepOrder = pages.currentEntry == nil && !playback.isShuffled
            && playback.isPlaying(fromAnyOrderOf: ranked)
        let rows = session.content.rows(for: keepOrder ? (visibleOrder ?? ranked) : ranked)
        VStack(spacing: 0) {
            if !rows.isEmpty {
                TopSongsHeader(rows: rows, session: session)
                    .collapsible(isShown: showsHeader, height: PlaylistHeader.height)
            }
            list(rows)
        }
        .environment(\.offersPlaylistHeader, true)
        .animation(CollapsibleHeader.motion, value: showsHeader)
        .onChange(of: keepOrder, initial: true) { _, active in
            visibleOrder = active ? ranked : nil
        }
        .onDisappear { visibleOrder = nil }
    }

    private func list(_ rows: [TrackRow]) -> some View {
        List(selection: $selection) {
            ForEach(rows.indices, id: \.self) { index in
                TopSongsRow(
                    rank: index + 1, track: rows[index], covers: session.covers,
                    isCurrent: playback.track?.id == rows[index].id, isPlaying: playback.isPlaying,
                    openArtist: { pages.open(.artist($0)) }
                )
                .tag(rows[index].id)
            }
        }
        .listStyle(.inset)
        .contextMenu(forSelectionType: TrackRow.ID.self) { ids in
            PageTrackMenu(rows: rows.filter { ids.contains($0.id) }, session: session, pages: pages) { play(ids, in: rows) }
        } primaryAction: { ids in
            play(ids, in: rows)
        }
        .overlay {
            if session.content.isLoaded, rows.isEmpty {
                ContentUnavailableView(
                    SmartList.mostPlayed.title, systemImage: SmartList.mostPlayed.systemImage,
                    description: Text(SmartList.mostPlayed.emptyDescription)
                )
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StatusBar(text: rows.isEmpty ? "" : Formats.summary(
                tracks: rows.count, seconds: rows.reduce(0) { $0 + $1.duration }, bytes: rows.reduce(0) { $0 + $1.size }
            ))
        }
        .trackMenuContext(TrackMenuContext(
            ids: selection, ordered: { rows.map(\.id).filter { selection.contains($0) } },
            content: session.content, playlists: session.playlists, reveal: { reveal($0) },
            playback: playback, play: { play(selection, in: rows) }
        ))
    }

    // MARK: - Playback

    private func play(_ ids: Set<TrackRow.ID>, in rows: [TrackRow]) {
        let all = rows.map(\.id)
        let chosen = all.filter { ids.contains($0) }
        if chosen.count == 1, let index = all.firstIndex(of: chosen[0]) {
            playback.play(trackIDs: all, startAt: index)
        } else if !chosen.isEmpty {
            playback.play(trackIDs: chosen, startAt: 0)
        }
    }

    private func reveal(_ wanted: BrowserSelection) {
        session.playlists.reveal = wanted
        session.playlists.selection = .music
    }

}

private struct TopSongsRow: View {
    let rank: Int
    let track: TrackRow
    let covers: CoverArtCache
    let isCurrent: Bool
    let isPlaying: Bool
    let openArtist: (String) -> Void

    @Environment(\.backgroundProminence) private var backgroundProminence

    private var accent: AnyShapeStyle {
        backgroundProminence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint)
    }

    var body: some View {
        HStack(spacing: Spacing.m) {
            rankLabel
                .frame(width: Self.rankWidth, alignment: .trailing)
            CoverView(id: track.coverArt, size: .thumbnail, covers: covers)
                .frame(width: CoverMetric.row, height: CoverMetric.row)
                .clipShape(.rect(cornerRadius: Radius.thumbnail, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: track.title)
                    .fontWeight(isCurrent ? .semibold : .medium)
                    .foregroundStyle(isCurrent ? accent : AnyShapeStyle(.primary))
                Group {
                    if track.artistCredits.isEmpty {
                        Text(verbatim: track.artist)
                    } else {
                        ArtistLinks(track.artistCredits) { openArtist($0.key) }
                    }
                }
                .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(verbatim: track.album)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: Self.albumWidth, alignment: .leading)
            PlayCountBadge(count: track.playCount)
                .accessibilityLabel(Text(Formats.count(track.playCount, one: String(localized: "play"), many: String(localized: "plays"))))
            Text(Formats.trackTime(seconds: track.duration))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: Self.timeWidth, alignment: .trailing)
        }
        .padding(.vertical, Spacing.xxs)
    }

    @ViewBuilder
    private var rankLabel: some View {
        if isCurrent {
            Image(systemName: isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                .foregroundStyle(accent)
                .accessibilityLabel(Text("Now Playing"))
        } else {
            Text(verbatim: rank.formatted())
                .font(.title3.weight(.bold))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(rank <= 3 ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
        }
    }

    private static let rankWidth: CGFloat = 32
    private static let albumWidth: CGFloat = 240
    private static let timeWidth: CGFloat = 52
}
private struct TopSongsHeader: View {
    let rows: [TrackRow]
    let session: AppModel.Session

    @State private var coverAccent: CoverAccent?

    init(rows: [TrackRow], session: AppModel.Session) {
        self.rows = rows
        self.session = session
        _coverAccent = State(initialValue: rows.first?.coverArt.flatMap { HeaderAccents.known[$0] })
    }

    private var playback: Playback { session.playback }
    private var leader: TrackRow { rows[0] }
    private var runnersUp: [Int] { Array(rows.indices.dropFirst().prefix(Self.runnerUpCount)) }

    private var accentColor: Color {
        switch coverAccent {
        case .color(let color): color
        case .monochrome, nil: Color.primary
        }
    }

    private var details: String {
        [
            Formats.count(rows.count, one: String(localized: "song"), many: String(localized: "songs")),
            Formats.count(rows.reduce(0) { $0 + $1.playCount }, one: String(localized: "play"), many: String(localized: "plays")),
        ].joined(separator: " · ")
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: Spacing.xxl) {
            leaderArtwork
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text("Smart Playlist")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(SmartList.mostPlayed.title)
                    .font(.largeTitle.weight(.bold))
                    .tracking(PlaylistHeader.titleTracking)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Text(verbatim: details)
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.top, Spacing.xxs)
                PlayShuffleButtons(
                    emphasis: .tinted(accentColor),
                    play: { PagePlayback.play(rows.map(\.id), with: playback) },
                    shuffle: { PagePlayback.shuffle(rows.map(\.id), with: playback) }
                )
                .frame(width: PlaylistHeader.buttonsWidth)
                .padding(.top, Spacing.m)
            }
            .layoutPriority(1)
            Spacer(minLength: Spacing.xl)
            ViewThatFits(in: .horizontal) {
                ranking
                Color.clear.frame(width: 0, height: 0)
            }
        }
        .padding(.horizontal, Spacing.xl)
        .padding(.top, Spacing.xl)
        .padding(.bottom, Spacing.l)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            LinearGradient(
                colors: [accentColor.opacity(coverAccent == nil ? 0 : PlaylistHeader.washOpacity), .clear],
                startPoint: .top, endPoint: .bottom
            )
        }
        .tint(accentColor)
        .animation(Motion.standard, value: coverAccent)
        .task(id: leader.coverArt) {
            coverAccent = await HeaderAccents.accent(of: leader.coverArt, covers: session.covers)
        }
    }

    private var leaderArtwork: some View {
        Button {
            playback.play(trackIDs: rows.map(\.id), startAt: 0)
        } label: {
            CoverView(id: leader.coverArt, size: .large, covers: session.covers)
                .frame(width: PlaylistHeader.artworkSide, height: PlaylistHeader.artworkSide)
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: leader.title)
                            .font(.callout.weight(.semibold))
                        Text(Formats.count(leader.playCount, one: String(localized: "play"), many: String(localized: "plays")))
                            .font(.caption)
                            .foregroundStyle(.white.opacity(Emphasis.secondaryOnArtwork))
                    }
                    .lineLimit(1)
                    .foregroundStyle(.white)
                    .padding(Spacing.m)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background {
                        LinearGradient(colors: [.clear, .black.opacity(Self.captionShade)], startPoint: .top, endPoint: .bottom)
                    }
                }
                .overlay(alignment: .topLeading) {
                    Text(verbatim: 1.formatted())
                        .font(.system(size: Self.leaderRankSize, weight: .heavy, design: .rounded))
                        .foregroundStyle(.white)
                        .frame(width: Self.leaderBadge, height: Self.leaderBadge)
                        .glassEffect(.regular.tint(accentColor), in: .circle)
                        .padding(Spacing.s)
                }
                .clipShape(.rect(cornerRadius: Radius.artwork))
                .elevation(.artwork)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: "\(leader.title) – \(leader.artist)"))
    }

    private var ranking: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            ForEach(runnersUp, id: \.self) { index in
                runnerUp(at: index)
            }
        }
        .fixedSize()
    }

    private func runnerUp(at index: Int) -> some View {
        let track = rows[index]
        return Button {
            playback.play(trackIDs: rows.map(\.id), startAt: index)
        } label: {
            HStack(spacing: Spacing.m) {
                Text(verbatim: (index + 1).formatted())
                    .font(.system(size: Self.rankSize, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.tint)
                    .frame(width: Self.rankWidth, alignment: .trailing)
                CoverView(id: track.coverArt, size: .thumbnail, covers: session.covers)
                    .frame(width: Self.runnerUpCover, height: Self.runnerUpCover)
                    .clipShape(.rect(cornerRadius: Radius.thumbnail))
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: track.title)
                        .font(.callout.weight(.semibold))
                    Text(verbatim: track.artist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .frame(width: Self.runnerUpTextWidth, alignment: .leading)
                PlayCountBadge(count: track.playCount)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: "\(track.title) – \(track.artist)"))
    }

    private static let runnerUpCount = 4
    private static let runnerUpCover: CGFloat = 40
    private static let runnerUpTextWidth: CGFloat = 180
    private static let rankSize: CGFloat = 26
    private static let rankWidth: CGFloat = 28
    private static let leaderRankSize: CGFloat = 20
    private static let leaderBadge: CGFloat = 38
    private static let captionShade = 0.6
}
#endif
