import Tokens
import LibraryStore
import SwiftUI

/// One row of a song list: cover or track number in front, then title and artist, the duration at the end.
///
/// The view knows nothing about playback or downloads; the caller tells it whether the song is currently
/// playing and whether its file is on the device.
public struct TrackLabel: View {
    /// What comes before the title.
    public enum Leading: Sendable {
        /// The album cover (mixed lists).
        case artwork
        /// The track number (within an album); `0` means unknown.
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

    /// Within an album the artist is enough; in mixed lists the album is added.
    private var subtitle: String {
        switch leading {
        case .number: track.artist
        case .artwork: [track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " — ")
        }
    }
}
