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
    private var openAlbum: ((String) -> Void)?
    private var play: (() -> Void)?
    private var isPlaying = false
    private var isSelected = false

    @State private var isHovering = false
    @Environment(\.backgroundProminence) private var backgroundProminence

    private var accent: AnyShapeStyle {
        isSelected || backgroundProminence == .increased ? AnyShapeStyle(.primary) : AnyShapeStyle(.tint)
    }

    public func albumNavigation(_ action: @escaping (String) -> Void) -> Self {
        var label = self
        label.openAlbum = action
        return label
    }

    public func artworkPlayback(isPlaying: Bool, action: @escaping () -> Void) -> Self {
        var label = self
        label.play = action
        label.isPlaying = isPlaying
        return label
    }

    public func rowSelection(_ selected: Bool) -> Self {
        var label = self
        label.isSelected = selected
        return label
    }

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
                        .overlay {
                            if let play, isHovering || isCurrent {
                                Button(action: play) {
                                    Image(systemName: playbackSymbol)
                                        .font(.body.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .background(.black.opacity(0.4))
                                        .contentShape(.rect)
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(isCurrent && isPlaying ? Text("Pause", bundle: .module) : Text("Play", bundle: .module))
                            }
                        }
                        .clipShape(.rect(cornerRadius: Radius.thumbnail))
                }
            case .number(let number):
                Group {
                    if isCurrent {
                        Image(systemName: "speaker.wave.2.fill")
                            .foregroundStyle(accent)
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
                    .foregroundStyle(isCurrent ? accent : AnyShapeStyle(.primary))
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
        .onHover { isHovering = $0 }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
    }

    private var playbackSymbol: String {
        guard isCurrent else { return "play.fill" }
        if isHovering { return isPlaying ? "pause.fill" : "play.fill" }
        return isPlaying ? "speaker.wave.2.fill" : "speaker.fill"
    }

    private var subtitleView: some View {
        HStack(spacing: 0) {
            if style.subtitle != .album {
                if let openArtist, !track.linkedArtists.isEmpty, track.linkedArtists.allSatisfy({ !$0.name.isEmpty }) {
                    ArtistLinks(track.linkedArtists, open: openArtist)
                } else {
                    Text(verbatim: track.artist)
                }
            }
            if case .artwork = leading,
               style.subtitle == .artistAndAlbum || style.subtitle == .album,
               !track.album.isEmpty {
                if style.subtitle == .artistAndAlbum, !track.artist.isEmpty {
                    Text(verbatim: " — ")
                }
                TrackAlbumLink(track: track, open: openAlbum)
            }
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


public struct TrackAlbumLink: View {
    let track: TrackRow
    let open: ((String) -> Void)?
    @State private var isHovered = false

    public init(track: TrackRow, open: ((String) -> Void)?) {
        self.track = track
        self.open = open
    }

    public var body: some View {
        if let id = track.albumID, !track.album.isEmpty, let open {
            Button { open(id) } label: {
                Text(verbatim: track.album).underline(isHovered)
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            #if os(macOS)
            .pointerStyle(.link)
            #endif
            .accessibilityHint(Text("Show Album", bundle: .module))
        } else {
            Text(verbatim: track.album)
        }
    }
}
