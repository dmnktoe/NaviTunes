import Tokens
import LibraryStore
import SwiftUI

public struct TrackLabel: View {
    public enum Leading: Sendable {
        case artwork
        case number(Int)
    }

    let track: TrackRow
    let covers: CoverArtCache
    let leading: Leading
    let isCurrent: Bool
    let isDownloaded: Bool

    public init(
        track: TrackRow, covers: CoverArtCache, leading: Leading = .artwork, isCurrent: Bool = false,
        isDownloaded: Bool = false
    ) {
        self.track = track
        self.covers = covers
        self.leading = leading
        self.isCurrent = isCurrent
        self.isDownloaded = isDownloaded
    }

    public var body: some View {
        HStack(spacing: Spacing.m) {
            switch leading {
            case .artwork:
                CoverView(id: track.coverArt, size: .thumbnail, covers: covers)
                    .frame(width: CoverMetric.row, height: CoverMetric.row)
                    .clipShape(.rect(cornerRadius: Radius.thumbnail))
            case .number(let number):
                Group {
                    if isCurrent {
                        Image(systemName: "speaker.wave.2.fill")
                            .foregroundStyle(.tint)
                    } else {
                        Text(number > 0 ? "\(number)" : "–")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline)
                .frame(width: 28)
            }

            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(track.title)
                    .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)

            Spacer(minLength: Spacing.s)

            if track.isStarred {
                Image(systemName: "heart.fill")
                    .font(.caption)
                    .foregroundStyle(.tint)
                    .accessibilityLabel(Text("Favorite", bundle: .module))
            }
            if isDownloaded {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("Downloaded", bundle: .module))
            }
            Text(Formats.trackTime(seconds: track.duration))
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
    }

    private var subtitle: String {
        switch leading {
        case .number: track.artist
        case .artwork: [track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " — ")
        }
    }
}

