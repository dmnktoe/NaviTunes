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

    @State private var selection = Set<TrackRow.ID>()

    private var playback: Playback { session.playback }
    private var rows: [TrackRow] { session.content.rows(for: smartLists.trackIDs[.mostPlayed] ?? []) }

    var body: some View {
        let rows = rows
        List(selection: $selection) {
            if !rows.isEmpty {
                hero(rows)
                    .listRowSeparator(.hidden)
                    .selectionDisabled()
                Section {
                    ForEach(rows.indices, id: \.self) { index in
                        TopSongsRow(
                            rank: index + 1, track: rows[index], covers: session.covers,
                            isCurrent: playback.track?.id == rows[index].id, isPlaying: playback.isPlaying,
                            openArtist: { pages.open(.artist($0)) }
                        )
                        .tag(rows[index].id)
                    }
                }
            }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .background(alignment: .top) {
            TopSongsGlow()
                .frame(height: Self.glowHeight)
        }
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
        .focusedSceneValue(\.trackMenu, TrackMenuContext(
            ids: selection, ordered: { rows.map(\.id).filter { selection.contains($0) } },
            content: session.content, playlists: session.playlists, reveal: { reveal($0) },
            playback: playback, play: { play(selection, in: rows) }
        ))
    }

    // MARK: - Hero

    private func hero(_ rows: [TrackRow]) -> some View {
        VStack(spacing: Spacing.xl) {
            Text(SmartList.mostPlayed.title)
                .font(.largeTitle.weight(.bold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .bottom, spacing: Spacing.xl) {
                if rows.count > 1 { podium(rows, rank: 2) }
                podium(rows, rank: 1)
                if rows.count > 2 { podium(rows, rank: 3) }
            }
            VStack(spacing: Spacing.m) {
                Text(verbatim: [
                    Formats.count(rows.count, one: String(localized: "song"), many: String(localized: "songs")),
                    Formats.count(rows.reduce(0) { $0 + $1.playCount }, one: String(localized: "play"), many: String(localized: "plays"))
                ].joined(separator: " · "))
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
                PlayShuffleButtons(
                    emphasis: .neutral,
                    play: { PagePlayback.play(rows.map(\.id), with: playback) },
                    shuffle: { PagePlayback.shuffle(rows.map(\.id), with: playback) }
                )
                .frame(maxWidth: Self.buttonsWidth)
            }
        }
        .padding(.horizontal, Spacing.s)
        .padding(.top, Spacing.l)
        .padding(.bottom, Spacing.xl)
    }

    private func podium(_ rows: [TrackRow], rank: Int) -> some View {
        let track = rows[rank - 1]
        return Button {
            playback.play(trackIDs: rows.map(\.id), startAt: rank - 1)
        } label: {
            PodiumTile(
                rank: rank, coverID: track.coverArt, title: track.title,
                detail: Formats.count(track.playCount, one: String(localized: "play"), many: String(localized: "plays")),
                covers: session.covers, side: rank == 1 ? Self.firstPodium : Self.otherPodium
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(Text(verbatim: "\(track.title) – \(track.artist)"))
        .contextMenu {
            PageTrackMenu(rows: [track], session: session, pages: pages) {
                playback.play(trackIDs: rows.map(\.id), startAt: rank - 1)
            }
        }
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

    private static let glowHeight: CGFloat = 520
    private static let buttonsWidth: CGFloat = 300
    private static let firstPodium: CGFloat = 176
    private static let otherPodium: CGFloat = 128
}

private struct TopSongsRow: View {
    let rank: Int
    let track: TrackRow
    let covers: CoverArtCache
    let isCurrent: Bool
    let isPlaying: Bool
    let openArtist: (String) -> Void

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
                    .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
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
                .foregroundStyle(.tint)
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
#endif
