#if os(macOS)
import AudioEngine
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct PlayerBar: View {
    let session: AppModel.Session
    let pages: LibraryPageStack

    @Environment(AppModel.self) private var app
    @State private var showsLoading = false
    @State private var width: CGFloat = 0

    static let height: CGFloat = 72
    static let artwork: CGFloat = 48
    static let inset = Spacing.l
    private static let widthStep: CGFloat = 40

    static func isShown(session: AppModel.Session, app: AppModel) -> Bool {
        session.playback.track != nil || app.syncProgress != nil || notice(app) != nil
    }

    var body: some View {
        Group {
            if Self.isShown(session: session, app: app) {
                content
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.height)
                    .background(.bar)
                    .overlay(alignment: .top) { Divider() }
                    .onGeometryChange(for: CGFloat.self) { ($0.size.width / Self.widthStep).rounded(.down) * Self.widthStep } action: {
                        width = $0
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.standard, value: Self.isShown(session: session, app: app))
        .task(id: session.playback.status == .loading) {
            guard session.playback.status == .loading else {
                withAnimation(.easeOut(duration: 0.35)) { showsLoading = false }
                return
            }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.25)) { showsLoading = true }
        }
    }

    @ViewBuilder
    private var content: some View {
        let playback = session.playback
        if let track = playback.track {
            NowPlaying(
                track: track, playback: playback, session: session, pages: pages,
                width: width, isLoading: showsLoading
            )
        } else if let progress = app.syncProgress {
            HStack(spacing: Spacing.m) {
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text("Syncing Library")
                        .font(.system(size: 12, weight: .semibold))
                    Text(progress.label)
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                SyncProgressBar(fraction: progress.fraction)
                    .frame(maxWidth: 220)
            }
            .lineLimit(1)
            .padding(.horizontal, Spacing.xl)
            .accessibilityElement(children: .combine)
        } else if let notice = Self.notice(app) {
            VStack(spacing: Spacing.xxs) {
                Text(notice.title)
                    .font(.system(size: 12, weight: .semibold))
                Text(notice.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            .padding(.horizontal, Spacing.xl)
            .help(notice.detail)
            .accessibilityElement(children: .combine)
        }
    }

    private static func notice(_ app: AppModel) -> (title: String, detail: String)? {
        switch app.connection {
        case .offline:
            (String(localized: "Server Unreachable"), String(localized: "Showing the library as of the last sync."))
        case .unauthorized:
            (String(localized: "Sign-In Failed"), String(localized: "Enter the password again under “Server”."))
        case .online, .unknown:
            nil
        }
    }
}

struct NowPlayingSubtitle: View {
    let track: TrackRow
    let openArtist: (String) -> Void
    var openAlbum: ((String) -> Void)?

    var body: some View {
        HStack(spacing: 0) {
            if track.artistCredits.isEmpty {
                Text(track.artist)
            } else {
                ArtistLinks(track.artistCredits) { openArtist($0.key) }
            }
            if !track.album.isEmpty {
                if hasArtist {
                    Text(verbatim: " — ")
                        .layoutPriority(1)
                }
                if let openAlbum, let albumID = track.albumID {
                    HoverLink(title: track.album, hint: String(localized: "Show Album")) { openAlbum(albumID) }
                } else {
                    Text(track.album)
                }
            }
        }
        .lineLimit(1)
    }

    private var hasArtist: Bool { !track.artistCredits.isEmpty || !track.artist.isEmpty }
}

private struct HoverLink: View {
    let title: String
    let hint: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .underline(isHovered)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .pointerStyle(.link)
        .accessibilityHint(hint)
    }
}

private struct NowPlaying: View {
    let track: TrackRow
    let playback: Playback
    let session: AppModel.Session
    let pages: LibraryPageStack
    let width: CGFloat
    let isLoading: Bool

    @AppStorage(SettingsKey.lcdShowsRemaining) private var showsRemaining = true

    private static let centerMinimum: CGFloat = 260
    private static let centerMaximum: CGFloat = 440
    private static let centerShare: CGFloat = 0.4
    private static let volumeMinimumWidth: CGFloat = 640
    private static let timeWidth: CGFloat = 38
    private static let buttonHeight: CGFloat = 28

    var body: some View {
        HStack(spacing: Spacing.l) {
            HStack(spacing: Spacing.m) {
                Artwork(track: track, covers: session.covers, isLoading: isLoading)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(track.title)
                        .font(.system(size: 13, weight: .semibold))
                    NowPlayingSubtitle(
                        track: track,
                        openArtist: { pages.open(.artist($0)) },
                        openAlbum: { pages.open(.album($0)) }
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

            VStack(spacing: Spacing.xs) {
                transport
                TimelineView(.animation(minimumInterval: 0.25, paused: !playback.isPositionRunning)) { context in
                    timeRow(at: playback.position(at: context.date))
                }
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
            .frame(width: min(Self.centerMaximum, max(Self.centerMinimum, width * Self.centerShare)))

            HStack(spacing: 0) {
                if width >= Self.volumeMinimumWidth {
                    VolumeSlider(playback: playback)
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, PlayerBar.inset)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isLoading ? String(localized: "Loading") : String(localized: "Now Playing"))
    }

    private var transport: some View {
        HStack(spacing: Spacing.l) {
            BarButton(String(localized: "Previous"), systemImage: "backward.fill", size: 14, height: Self.buttonHeight) {
                playback.previous()
            }
            .help("Go to the beginning of the song; at the beginning, go to the previous song")
            BarButton(
                playback.isPlaying ? String(localized: "Pause") : String(localized: "Play"),
                systemImage: playback.isPlaying ? "pause.fill" : "play.fill", size: 20, height: Self.buttonHeight
            ) {
                playback.togglePlayPause()
            }
            .help(playback.isPlaying ? String(localized: "Pause") : String(localized: "Play"))
            BarButton(String(localized: "Next"), systemImage: "forward.fill", size: 14, height: Self.buttonHeight) {
                playback.next()
            }
            .help("Next")
        }
    }

    private func timeRow(at position: TimeInterval) -> some View {
        let trailing = trailingTime(at: position)
        return HStack(spacing: Spacing.s) {
            Text(Formats.trackTime(seconds: Int(position)))
                .frame(width: Self.timeWidth, alignment: .trailing)
                .accessibilityHidden(true)
            Scrubber(
                position: position, duration: playback.duration,
                downloaded: playback.downloaded, ink: .labelColor
            ) { playback.seek(to: $0) }
            .fixedSize(horizontal: false, vertical: true)
            Button(trailing) { showsRemaining.toggle() }
                .buttonStyle(.plain)
                .frame(width: Self.timeWidth, alignment: .leading)
                .help("Click to switch between remaining time and total duration")
                .accessibilityLabel(timeLabel(trailing))
        }
    }

    private func timeLabel(_ trailingTime: String) -> String {
        showsRemaining ? String(localized: "Remaining time \(trailingTime)") : String(localized: "Duration \(trailingTime)")
    }

    private func trailingTime(at position: TimeInterval) -> String {
        let total = Int(playback.duration)
        guard showsRemaining else { return Formats.trackTime(seconds: total) }
        return "-" + Formats.trackTime(seconds: max(0, total - Int(position)))
    }
}

private struct Artwork: View {
    let track: TrackRow
    let covers: CoverArtCache
    let isLoading: Bool

    var body: some View {
        CoverView(id: track.coverArt, size: .thumbnail, covers: covers)
            .frame(width: PlayerBar.artwork, height: PlayerBar.artwork)
            .clipShape(.rect(cornerRadius: Radius.thumbnail))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.thumbnail)
                    .strokeBorder(.primary.opacity(0.12), lineWidth: Stroke.hairline)
            }
            .opacity(isLoading ? 0.55 : 1)
            .overlay {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .transition(.opacity)
                }
            }
            .accessibilityHidden(true)
    }
}

private struct BarButton: View {
    private static let symbolSpeed = 2.5

    let title: String
    let systemImage: String
    let size: CGFloat
    let height: CGFloat
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    init(_ title: String, systemImage: String, size: CGFloat, height: CGFloat, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.size = size
        self.height = height
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace, options: .speed(Self.symbolSpeed)))
                .frame(width: height + Spacing.xs, height: height)
                .background(isHovered && isEnabled ? Palette.hoverFill : .clear, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .foregroundStyle(isEnabled ? .primary : .tertiary)
        .onHover { isHovered = $0 }
        .allowsWindowActivationEvents(true)
        .accessibilityLabel(Text(title))
    }
}

private struct VolumeSlider: View {
    let playback: Playback

    private static let width: CGFloat = 110
    private static let icon: CGFloat = 11

    var body: some View {
        HStack(spacing: Spacing.xs) {
            Image(systemName: "speaker.fill")
                .font(.system(size: Self.icon))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Slider(value: Binding(get: { playback.volume }, set: { playback.setVolume($0) })) {
                Text("Volume")
            }
            .labelsHidden()
            .controlSize(.small)
            .frame(width: Self.width)
            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: Self.icon))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
    }
}

private struct SyncProgressBar: View {
    let fraction: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Capsule()
            .strokeBorder(.primary.opacity(0.6), lineWidth: 1)
            .frame(height: 7)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    let inner = proxy.size.width - 4
                    if let fraction {
                        Capsule()
                            .fill(Color.primary.opacity(0.75))
                            .frame(width: max(3, inner * fraction))
                            .animation(.linear(duration: 0.15), value: fraction)
                    } else if reduceMotion {
                        Capsule().fill(Color.primary.opacity(0.35))
                    } else {
                        TimelineView(.animation) { context in
                            let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.6) / 1.6
                            let position = phase < 0.5 ? phase * 2 : (1 - phase) * 2
                            Capsule()
                                .fill(Color.primary.opacity(0.75))
                                .frame(width: inner * 0.3)
                                .offset(x: inner * 0.7 * position)
                        }
                    }
                }
                .padding(2)
            }
            .accessibilityHidden(true)
    }
}

struct StatusBarAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

struct StatusBarHeightKey: PreferenceKey {
    static var defaultValue: CGFloat { 0 }

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct StatusBarPresenceKey: PreferenceKey {
    static var defaultValue: Bool { false }

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

extension EnvironmentValues {
    @Entry var playerBarClearance: CGFloat = 0
    @Entry var besideStatusBarInset: CGFloat = 0
}
#endif
