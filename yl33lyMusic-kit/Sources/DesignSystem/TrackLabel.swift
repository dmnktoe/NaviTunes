import Tokens
import LibraryStore
import SwiftUI

public struct TrackLabel<Accessory: View>: View {
    public enum Leading: Sendable {
        case artwork
        case number(Int)
    }

    let track: TrackRow
    let covers: CoverArtCache
    let leading: Leading
    let isCurrent: Bool
    let isDownloaded: Bool
    let openArtist: ((ArtistCredit) -> Void)?
    let accessory: Accessory

    public init(
        track: TrackRow, covers: CoverArtCache, leading: Leading = .artwork, isCurrent: Bool = false,
        isDownloaded: Bool = false, openArtist: ((ArtistCredit) -> Void)? = nil, @ViewBuilder accessory: () -> Accessory
    ) {
        self.track = track
        self.covers = covers
        self.leading = leading
        self.isCurrent = isCurrent
        self.isDownloaded = isDownloaded
        self.openArtist = openArtist
        self.accessory = accessory()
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
                subtitleView
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)

            Spacer(minLength: Spacing.s)

            if track.isStarred {
                Image(systemName: "heart.fill")
                    .font(.caption)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityLabel(Text("Favorite", bundle: .module))
            }
            if isDownloaded {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("Downloaded", bundle: .module))
            }
            accessory
            Text(Formats.trackTime(seconds: track.duration))
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private var subtitleView: some View {
        if let openArtist, !track.artistCredits.isEmpty {
            HStack(spacing: 0) {
                ArtistLinks(track.artistCredits, open: openArtist)
                if case .artwork = leading, !track.album.isEmpty {
                    Text(verbatim: " — " + track.album)
                }
            }
        } else {
            Text(subtitle)
        }
    }

    private var subtitle: String {
        switch leading {
        case .number: track.artist
        case .artwork: [track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " — ")
        }
    }
}

extension TrackLabel where Accessory == EmptyView {
    public init(
        track: TrackRow, covers: CoverArtCache, leading: Leading = .artwork, isCurrent: Bool = false,
        isDownloaded: Bool = false, openArtist: ((ArtistCredit) -> Void)? = nil
    ) {
        self.init(
            track: track, covers: covers, leading: leading, isCurrent: isCurrent, isDownloaded: isDownloaded,
            openArtist: openArtist
        ) {
            EmptyView()
        }
    }
}
