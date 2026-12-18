#if os(iOS)
import AppIntents
import NowPlayingShare
import SwiftUI
import Tokens
import WidgetKit

struct NowPlayingWidgetView: View {
    let entry: NowPlayingEntry

    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .systemMedium: medium
            case .systemLarge: large
            default: small
            }
        }
        .foregroundStyle(.white)
        .containerBackground(for: .widget) {
            WidgetBackground(tint: entry.snapshot?.tint)
        }
        .widgetURL(link?.url)
    }

    private var snapshot: NowPlayingSnapshot? { entry.snapshot }
    private var resume: WidgetItem? { entry.resume }

    private var link: WidgetLink? {
        if snapshot != nil { return .nowPlaying }
        return resume.map { .album($0.id) }
    }
    private var isPlaying: Bool { snapshot?.isPlaying ?? false }

    // MARK: - Families

    private var small: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                cover(cornerRadius: Radius.thumbnail)
                    .frame(width: Self.smallCover, height: Self.smallCover)
                Spacer(minLength: 0)
                badge
            }
            Spacer(minLength: Spacing.xs)
            titles(titleFont: .subheadline.weight(.semibold), lines: 1)
            Spacer(minLength: Spacing.xs)
            playButton
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var medium: some View {
        HStack(spacing: Spacing.l) {
            linkedCover(cornerRadius: Radius.tile)
            nowPlayingColumn
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            HStack(spacing: Spacing.l) {
                linkedCover(cornerRadius: Radius.tile)
                    .frame(width: Self.largeCover, height: Self.largeCover)
                nowPlayingColumn
            }
            .frame(height: Self.largeCover)
            Rectangle()
                .fill(WidgetText.separator)
                .frame(height: Stroke.hairline)
            WidgetSectionHeader(title: String(localized: "Recently Played", bundle: .module))
            if entry.recentlyPlayed.isEmpty {
                Text("Albums you play appear here.", bundle: .module)
                    .font(.footnote)
                    .foregroundStyle(WidgetText.secondary)
            } else {
                VStack(spacing: Spacing.s) {
                    ForEach(entry.recentlyPlayed) { item in
                        recentRow(item)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Parts

    private func cover(cornerRadius: CGFloat) -> some View {
        WidgetCover(key: snapshot?.cover ?? resume?.cover, cornerRadius: cornerRadius)
    }

    @ViewBuilder
    private func linkedCover(cornerRadius: CGFloat) -> some View {
        if let url = coverLink?.url {
            Link(destination: url) { cover(cornerRadius: cornerRadius) }
        } else {
            cover(cornerRadius: cornerRadius)
        }
    }

    private var coverLink: WidgetLink? {
        guard let snapshot, !snapshot.isLive, let albumID = snapshot.albumID else { return nil }
        return .album(albumID)
    }

    @ViewBuilder
    private var badge: some View {
        if snapshot?.isLive == true {
            LiveTag()
        } else {
            LogoMark(height: Self.glyphHeight)
                .foregroundStyle(WidgetText.secondary)
                .widgetAccentable()
        }
    }

    private var nowPlayingColumn: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                if snapshot != nil {
                    WidgetSectionHeader(title: String(localized: "Now Playing", bundle: .module))
                } else if resume != nil {
                    WidgetSectionHeader(title: String(localized: "Continue Listening", bundle: .module))
                }
                Spacer(minLength: Spacing.xs)
                badge
            }
            Spacer(minLength: Spacing.xs)
            titles(titleFont: .headline, lines: 2)
            Spacer(minLength: Spacing.s)
            HStack(spacing: Spacing.s) {
                playButton
                if snapshot != nil {
                    Button(intent: NextTrackIntent()) {
                        WidgetRoundLabel(
                            title: snapshot?.isLive == true ? WidgetText.nextStationTitle : WidgetText.nextTitle,
                            systemImage: "forward.fill", diameter: Self.controlHeight
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func titles(titleFont: Font, lines: Int) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            if let snapshot {
                Text(snapshot.title)
                    .font(titleFont)
                    .lineLimit(lines)
                Text(snapshot.artist)
                    .font(.footnote)
                    .foregroundStyle(WidgetText.secondary)
                    .lineLimit(1)
            } else if let resume {
                Text(resume.title)
                    .font(titleFont)
                    .lineLimit(lines)
                Text(resume.subtitle)
                    .font(.footnote)
                    .foregroundStyle(WidgetText.secondary)
                    .lineLimit(1)
            } else {
                Text("Not Playing", bundle: .module)
                    .font(titleFont)
                    .lineLimit(Self.idleTitleLines)
            }
        }
    }

    @ViewBuilder
    private var playButton: some View {
        if snapshot == nil, let resume {
            Button(intent: PlayAlbumIntent(albumID: resume.id)) {
                WidgetCapsuleLabel(title: WidgetText.playTitle, systemImage: "play.fill")
                    .frame(height: Self.controlHeight)
            }
            .buttonStyle(.plain)
        } else {
            Button(intent: TogglePlaybackIntent()) {
                WidgetCapsuleLabel(
                    title: isPlaying ? WidgetText.pauseTitle : WidgetText.playTitle,
                    systemImage: isPlaying ? "pause.fill" : "play.fill"
                )
                .frame(height: Self.controlHeight)
            }
            .buttonStyle(.plain)
        }
    }

    private func recentRow(_ item: WidgetItem) -> some View {
        HStack(spacing: Spacing.s) {
            if let url = WidgetLink.album(item.id).url {
                Link(destination: url) { recentLabel(item) }
            } else {
                recentLabel(item)
            }
            Button(intent: PlayAlbumIntent(albumID: item.id)) {
                WidgetRoundLabel(title: WidgetText.playTitle, systemImage: "play.fill", diameter: Self.controlHeight)
            }
            .buttonStyle(.plain)
        }
    }

    private func recentLabel(_ item: WidgetItem) -> some View {
        HStack(spacing: Spacing.m) {
            WidgetCover(key: item.cover, cornerRadius: Radius.thumbnail)
                .frame(width: Self.rowCover, height: Self.rowCover)
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(item.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Text(item.subtitle)
                    .font(.caption)
                    .foregroundStyle(WidgetText.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }

    private static let smallCover: CGFloat = 56
    private static let largeCover: CGFloat = 116
    private static let rowCover: CGFloat = CoverMetric.row
    private static let glyphHeight: CGFloat = 14
    private static let controlHeight: CGFloat = 28
    private static let idleTitleLines = 2
}

#Preview("Small", as: .systemSmall) {
    NowPlayingWidget()
} timeline: {
    NowPlayingEntry.placeholder()
    NowPlayingEntry(date: .now, snapshot: nil, shelf: .sample)
    NowPlayingEntry(date: .now, snapshot: nil, shelf: WidgetShelf())
}

#Preview("Medium", as: .systemMedium) {
    NowPlayingWidget()
} timeline: {
    NowPlayingEntry.placeholder()
    NowPlayingEntry(date: .now, snapshot: nil, shelf: .sample)
}

#Preview("Large", as: .systemLarge) {
    NowPlayingWidget()
} timeline: {
    NowPlayingEntry.placeholder()
}
#endif
