#if os(macOS)
import DesignSystem
import LibraryStore
import SwiftUI
import Tokens

struct CompactTrackRow: View {
    enum Layout {
        case search
        case ranking(Int)
    }

    let track: TrackRow
    let covers: CoverArtCache
    let layout: Layout
    let isCurrent: Bool
    let isPlaying: Bool
    let isSelected: Bool
    let openArtist: (String) -> Void
    let openAlbum: (String) -> Void
    var play: (() -> Void)?

    @Environment(\.backgroundProminence) private var backgroundProminence

    private var usesSelectionColors: Bool { isSelected || backgroundProminence == .increased }

    var body: some View {
        HStack(spacing: Spacing.m) {
            if case .ranking(let rank) = layout {
                rankLabel(rank)
            }
            label
                .environment(\.trackLabelStyle, TrackLabelStyle(subtitle: .artist, showsDuration: false, showsFavorite: false))
                .frame(maxWidth: .infinity, alignment: .leading)
            TrackAlbumLink(track: track, open: openAlbum)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: 240, alignment: .leading)
            if case .ranking = layout {
                PlayCountBadge(count: track.playCount)
                    .accessibilityLabel(Text(Formats.count(track.playCount, one: String(localized: "play"), many: String(localized: "plays"))))
            }
            Text(Formats.trackTime(seconds: track.duration))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 52, alignment: .trailing)
        }
        .padding(.vertical, Spacing.xxs)
    }

    private var label: TrackLabel<EmptyView> {
        let label = TrackLabel(track: track, covers: covers, isCurrent: isCurrent, openArtist: { openArtist($0.key) })
            .rowSelection(usesSelectionColors)
        if let play { return label.artworkPlayback(isPlaying: isPlaying, action: play) }
        return label
    }

    @ViewBuilder
    private func rankLabel(_ rank: Int) -> some View {
        Group {
            if isCurrent {
                Image(systemName: isPlaying ? "speaker.wave.2.fill" : "speaker.fill")
                    .foregroundStyle(usesSelectionColors ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint))
                    .accessibilityLabel(Text("Now Playing"))
            } else {
                Text(verbatim: rank.formatted())
                    .font(.title3.weight(.bold))
                    .fontDesign(.rounded)
                    .monospacedDigit()
                    .accessibilityLabel(Text("Rank \(rank)"))
                    .foregroundStyle(rank <= 3 && !usesSelectionColors ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
        }
        .frame(width: 32, alignment: .trailing)
    }
}
#endif
