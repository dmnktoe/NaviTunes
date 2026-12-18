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

    @Environment(\.trackLabelStyle) private var style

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
                if style.showsArtwork {
                    CoverView(id: track.coverArt, size: .thumbnail, covers: covers)
                        .frame(width: style.artworkSide, height: style.artworkSide)
                        .clipShape(.rect(cornerRadius: Radius.thumbnail))
                }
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
                    .transformEnvironment(\.font) { font in
                        if let title = style.titleFont { font = title }
                    }
                    .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                if style.subtitle != .none {
                    subtitleView
                        .font(style.subtitleFont)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)

            Spacer(minLength: Spacing.s)

            if track.isStarred, style.showsFavorite {
                Image(systemName: "heart.fill")
                    .font(.caption)
                    .foregroundStyle(Palette.favorite)
                    .accessibilityLabel(Text("Favorite", bundle: .module))
            }
            if isDownloaded {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(Text("Downloaded", bundle: .module))
            }
            accessory
            if style.showsDuration {
                Text(Formats.trackTime(seconds: track.duration))
                    .font(style.subtitleFont)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, style.verticalPadding)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private var subtitleView: some View {
        if let openArtist, !track.artistCredits.isEmpty {
            HStack(spacing: 0) {
                ArtistLinks(track.artistCredits, open: openArtist)
                if case .artwork = leading, style.subtitle == .artistAndAlbum, !track.album.isEmpty {
                    Text(verbatim: " — " + track.album)
                }
            }
        } else {
            Text(subtitle)
        }
    }

    private var subtitle: String {
        switch (leading, style.subtitle) {
        case (.number, _), (.artwork, .artist), (.artwork, .none): track.artist
        case (.artwork, .artistAndAlbum): [track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " — ")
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
