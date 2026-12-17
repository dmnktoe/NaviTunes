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
                                rank: index + 1, track: track, session: session,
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
                play: { playback.playInOrder(rows.map(\.id)) },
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
            PodiumTile(rank: rank, track: track, covers: session.covers)
        }
        .buttonStyle(PressStyle())
        .contextMenu { TrackMenu(track: track, session: session) }
    }

    private static let margin: CGFloat = Spacing.l + Spacing.xs
    private static let buttonsMaxWidth: CGFloat = 520
}

// MARK: - Podium

private struct PodiumTile: View {
    let rank: Int
    let track: TrackRow
    let covers: CoverArtCache

    var body: some View {
        VStack(spacing: Spacing.s) {
            CoverView(id: track.coverArt, size: rank == 1 ? .large : .grid, covers: covers)
                .frame(width: side, height: side)
                .clipShape(.rect(cornerRadius: Radius.artwork, style: .continuous))
                .elevation(rank == 1 ? .artwork : .tile)
                .overlay(alignment: .bottom) {
                    RankMedal(rank: rank)
                        .offset(y: Self.medalSize / 2)
                }
                .padding(.bottom, Self.medalSize / 2)
            VStack(spacing: 1) {
                Text(verbatim: track.title)
                    .font(.footnote.weight(.semibold))
                Text(Formats.count(track.playCount, one: String(localized: "play"), many: String(localized: "plays")))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .frame(width: side)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }

    private var side: CGFloat { rank == 1 ? Self.firstSide : Self.otherSide }

    private static let firstSide: CGFloat = 136
    private static let otherSide: CGFloat = 100
    static let medalSize: CGFloat = 34
}

private struct RankMedal: View {
    let rank: Int

    var body: some View {
        Text(verbatim: rank.formatted())
            .font(.subheadline.weight(.heavy))
            .fontDesign(.rounded)
            .monospacedDigit()
            .foregroundStyle(.white)
            .frame(width: PodiumTile.medalSize, height: PodiumTile.medalSize)
            .glassEffect(.regular.tint(tint), in: .circle)
            .accessibilityHidden(true)
    }

    private var tint: Color {
        switch rank {
        case 1: Color(red: 0.93, green: 0.72, blue: 0.2)
        case 2: Color(red: 0.62, green: 0.66, blue: 0.72)
        default: Color(red: 0.76, green: 0.5, blue: 0.3)
        }
    }
}

// MARK: - Rows

private struct TopSongRow: View {
    let rank: Int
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
            Label {
                Text(verbatim: track.playCount.formatted())
            } icon: {
                Image(systemName: "play.fill")
                    .imageScale(.small)
            }
            .labelStyle(PlayCountLabelStyle())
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

    private static let rankWidth: CGFloat = 36
    private static let coverSide: CGFloat = 48
    private static let menuSize: CGFloat = 32
}

private struct PlayCountLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Spacing.xs) {
            configuration.icon
            configuration.title
        }
        .font(.caption.weight(.semibold))
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .padding(.horizontal, Spacing.s)
        .padding(.vertical, Spacing.xs)
        .background(.fill.tertiary, in: .capsule)
    }
}

// MARK: - Backdrop

private struct TopSongsBackdrop: View {
    let scrollOffset: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            Color(.systemBackground)
            LinearGradient(
                stops: [
                    .init(color: .pink.opacity(Self.glow), location: 0),
                    .init(color: .orange.opacity(Self.glow * Self.midShare), location: 0.55),
                    .init(color: .orange.opacity(0), location: 1)
                ],
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: Self.height)
            .offset(y: -max(scrollOffset, 0))
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private static let glow = 0.38
    private static let midShare = 0.4
    private static let height: CGFloat = 560
}
#endif
