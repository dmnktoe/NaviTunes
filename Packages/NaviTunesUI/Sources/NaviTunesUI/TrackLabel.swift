import DesignTokens
import LibraryStore
import SwiftUI

/// Eine Zeile einer Titelliste: vorn Cover oder Titelnummer, dann Titel und Interpret, hinten die Dauer.
///
/// Die Ansicht weiß nichts von der Wiedergabe; ob der Titel gerade läuft, sagt ihr der Aufrufer.
public struct TrackLabel: View {
    /// Was vor dem Titel steht.
    public enum Leading: Sendable {
        /// Das Cover des Albums (gemischte Listen).
        case artwork
        /// Die Titelnummer (innerhalb eines Albums); `0` bedeutet unbekannt.
        case number(Int)
    }

    let track: TrackRow
    let covers: CoverArtCache
    let leading: Leading
    let isCurrent: Bool

    public init(track: TrackRow, covers: CoverArtCache, leading: Leading = .artwork, isCurrent: Bool = false) {
        self.track = track
        self.covers = covers
        self.leading = leading
        self.isCurrent = isCurrent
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
                    .accessibilityLabel("Favorit")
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

    /// Im Album genügt der Interpret; in gemischten Listen steht das Album dabei.
    private var subtitle: String {
        switch leading {
        case .number: track.artist
        case .artwork: [track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " — ")
        }
    }
}
