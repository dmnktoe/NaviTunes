#if os(iOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct TopSongsScreen: View {
    let session: AppModel.Session
    let smartLists: SmartLists

    @State private var scrollOffset: CGFloat = 0

    private var playback: Playback { session.playback }
    private var ids: [String] { smartLists.trackIDs[.mostPlayed] ?? [] }
    private var rows: [TrackRow] { session.content.rows(for: ids) }

    var body: some View {
        let rows = rows
        List {
            if !rows.isEmpty {
                Section {
                    hero(rows)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
                .listSectionSeparator(.hidden)
                Section {
                    ForEach(rows.indices, id: \.self) { index in
                        let track = rows[index]
                        Button {
                            playback.play(trackIDs: rows.map(\.id), startAt: index)
                        } label: {
                            TopSongRow(
                                rank: index + 1, count: rows.count, track: track, session: session,
                                isCurrent: playback.track?.id == track.id
                            )
                        }
                        .buttonStyle(PressStyle())
                        .trackActions(track, session: session)
                        .listRowInsets(EdgeInsets(top: 0, leading: Self.margin, bottom: 0, trailing: Self.margin))
                        .listRowBackground(Color.clear)
                    }
                }
                .listSectionSeparator(.hidden, edges: .top)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background { TopSongsBackdrop(scrollOffset: scrollOffset) }
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top
        } action: { _, offset in
            scrollOffset = offset
        }
        .navigationTitle(SmartList.mostPlayed.title)
        .overlay {
            if rows.isEmpty {
                ContentUnavailableView(
                    SmartList.mostPlayed.title, systemImage: SmartList.mostPlayed.systemImage,
                    description: Text(SmartList.mostPlayed.emptyDescription)
                )
            }
        }
    }

    // MARK: Hero

    private func hero(_ rows: [TrackRow]) -> some View {
        VStack(spacing: Spacing.xl) {
            HStack(alignment: .bottom, spacing: Spacing.m) {
                if rows.count > 1 { podium(rows[1], rank: 2, rows: rows) }
                podium(rows[0], rank: 1, rows: rows)
                if rows.count > 2 { podium(rows[2], rank: 3, rows: rows) }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, Spacing.m)
            Text(verbatim: [
                Formats.count(rows.count, one: String(localized: "song"), many: String(localized: "songs")),
                Formats.count(rows.reduce(0) { $0 + $1.playCount }, one: String(localized: "play"), many: String(localized: "plays"))
            ].joined(separator: " · "))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            PlayShuffleButtons(
                emphasis: .neutral,
                isPlaying: playback.isPlaying(fromAnyOrderOf: rows.map(\.id)) && playback.isPlaying,
                play: {
                    if playback.isPlaying(fromAnyOrderOf: rows.map(\.id)) {
                        playback.togglePlayPause()
                    } else {
                        playback.playInOrder(rows.map(\.id))
                    }
                },
                shuffle: { playback.playShuffled(rows.map(\.id)) }
            )
            .frame(maxWidth: Self.buttonsMaxWidth)
        }
        .padding(.horizontal, Self.margin)
        .padding(.bottom, Spacing.l)
    }

    private func podium(_ track: TrackRow, rank: Int, rows: [TrackRow]) -> some View {
        Button {
            playback.play(trackIDs: rows.map(\.id), startAt: rank - 1)
        } label: {
            PodiumTile(
                rank: rank, coverID: track.coverArt, title: track.title,
                detail: Formats.count(track.playCount, one: String(localized: "play"), many: String(localized: "plays")),
                covers: session.covers, side: rank == 1 ? Self.firstPodium : Self.otherPodium
            )
        }
        .buttonStyle(PressStyle())
        .contextMenu { TrackMenu(track: track, session: session) }
    }

    private static let margin: CGFloat = Spacing.l + Spacing.xs
    private static let buttonsMaxWidth: CGFloat = 520
    private static let firstPodium: CGFloat = 136
    private static let otherPodium: CGFloat = 100
}

// MARK: - Rows

private struct TopSongRow: View {
    let rank: Int
    let count: Int
    let track: TrackRow
    let session: AppModel.Session
    let isCurrent: Bool

    var body: some View {
        HStack(spacing: Spacing.m) {
            Text(verbatim: rank.formatted())
                .font(.title3.weight(.bold))
                .fontDesign(.rounded)
                .monospacedDigit()
                .foregroundStyle(rank <= 3 ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .opacity(rankOpacity)
                .frame(width: Self.rankWidth)
            CoverView(id: track.coverArt, size: .thumbnail, covers: session.covers)
                .frame(width: Self.coverSide, height: Self.coverSide)
                .clipShape(.rect(cornerRadius: Radius.thumbnail, style: .continuous))
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: track.title)
                    .font(.body.weight(isCurrent ? .semibold : .regular))
                    .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                Text(verbatim: track.artist)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: Spacing.s)
            PlayCountBadge(count: track.playCount)
                .accessibilityLabel(Text(Formats.count(track.playCount, one: String(localized: "play"), many: String(localized: "plays"))))
            Menu {
                TrackMenu(track: track, session: session)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .frame(width: Self.menuSize, height: Self.menuSize)
                    .contentShape(.rect)
            }
            .menuIndicator(.hidden)
            .accessibilityLabel(Text("More"))
        }
        .padding(.vertical, Spacing.s)
        .contentShape(.rect)
    }

    private var rankOpacity: Double {
        let fromEnd = count - rank
        guard rank > 3, fromEnd < Self.fadingRanks else { return 1 }
        return 1 - Double(Self.fadingRanks - fromEnd) / Double(Self.fadingRanks + 1)
    }

    private static let fadingRanks = 5
    private static let rankWidth: CGFloat = 36
    private static let coverSide: CGFloat = 48
    private static let menuSize: CGFloat = 32
}

// MARK: - Backdrop

private struct TopSongsBackdrop: View {
    let scrollOffset: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemBackground)
            TopSongsGlow()
                .frame(height: Self.height)
                .offset(y: -max(scrollOffset, 0))
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private static let height: CGFloat = 560
}
#endif
