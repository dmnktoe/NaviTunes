#if os(macOS)
import AudioEngine
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct PlayerBar: View {
    let session: AppModel.Session
    let tint: CoverTint
    let pages: LibraryPageStack

    @Environment(AppModel.self) private var app
    @State private var showsLoading = false
    @State private var width: CGFloat = 0

    static let height: CGFloat = 56
    static let clearance: CGFloat = height + 2 * Spacing.m
    static let maximumWidth: CGFloat = 1100
    private static let widthStep: CGFloat = 40
    private static let glassTint = 0.7

    static func isShown(session: AppModel.Session, app: AppModel) -> Bool {
        session.playback.track != nil || app.syncProgress != nil || notice(app) != nil
    }

    var body: some View {
        Group {
            if Self.isShown(session: session, app: app) {
                content
                    .frame(height: Self.height)
                    .frame(maxWidth: Self.maximumWidth)
                    .glassEffect(.regular.tint(Color(nsColor: .windowBackgroundColor).opacity(Self.glassTint)), in: .capsule)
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
                glow: tint.palette.isColorful ? tint.palette.accent : nil, width: width, isLoading: showsLoading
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
    let glow: Color?
    let width: CGFloat
    let isLoading: Bool

    @AppStorage(SettingsKey.lcdShowsRemaining) private var showsRemaining = true
    @State private var showsQueue = false

    private static let centerMinimum: CGFloat = 240
    private static let centerMaximum: CGFloat = 440
    private static let centerShare: CGFloat = 0.38
    private static let modesMinimumWidth: CGFloat = 640
    private static let volumeMinimumWidth: CGFloat = 840

    var body: some View {
        HStack(spacing: Spacing.l) {
            HStack(spacing: Spacing.m) {
                SpinningDisc(track: track, playback: playback, covers: session.covers, glow: glow, isLoading: isLoading)
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(track.title)
                        .font(.system(size: 13, weight: .semibold))
                    NowPlayingSubtitle(
                        track: track,
                        openArtist: { pages.open(.artist($0)) },
                        openAlbum: { pages.open(.album($0)) }
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: Spacing.xxs) {
                transport
                TimelineView(.animation(minimumInterval: 0.25, paused: !playback.isPositionRunning)) { context in
                    timeRow(at: playback.position(at: context.date))
                }
                .font(.system(size: 10))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
            .frame(width: min(Self.centerMaximum, max(Self.centerMinimum, width * Self.centerShare)))

            HStack(spacing: Spacing.s) {
                if width >= Self.modesMinimumWidth {
                    modes
                }
                if width >= Self.volumeMinimumWidth {
                    VolumeSlider(playback: playback)
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.leading, Spacing.s)
        .padding(.trailing, Spacing.l)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isLoading ? String(localized: "Loading") : String(localized: "Now Playing"))
    }

    private var transport: some View {
        HStack(spacing: Spacing.l) {
            BarButton(String(localized: "Previous"), systemImage: "backward.fill", size: 13) { playback.previous() }
                .help("Go to the beginning of the song; at the beginning, go to the previous song")
            BarButton(
                playback.isPlaying ? String(localized: "Pause") : String(localized: "Play"),
                systemImage: playback.isPlaying ? "pause.fill" : "play.fill", size: 18
            ) {
                playback.togglePlayPause()
            }
            .help(playback.isPlaying ? String(localized: "Pause") : String(localized: "Play"))
            BarButton(String(localized: "Next"), systemImage: "forward.fill", size: 13) { playback.next() }
                .help("Next")
        }
    }

    private func timeRow(at position: TimeInterval) -> some View {
        let trailing = trailingTime(at: position)
        return HStack(spacing: Spacing.xs) {
            Text(Formats.trackTime(seconds: Int(position)))
                .frame(minWidth: 30, alignment: .trailing)
                .accessibilityHidden(true)
            Scrubber(
                position: position, duration: playback.duration,
                downloaded: playback.downloaded, ink: .labelColor
            ) { playback.seek(to: $0) }
            Button(trailing) { showsRemaining.toggle() }
                .buttonStyle(.plain)
                .frame(minWidth: 34, alignment: .leading)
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

    private var modes: some View {
        HStack(spacing: Spacing.xxs) {
            BarToggle(systemImage: "shuffle", isOn: playback.isShuffled, label: String(localized: "Shuffle")) {
                playback.setShuffled(!playback.isShuffled)
            }
            BarToggle(
                systemImage: playback.repeatMode == .one ? "repeat.1" : "repeat",
                isOn: playback.repeatMode != .off, label: repeatLabel
            ) {
                playback.cycleRepeatMode()
            }
            BarToggle(systemImage: "list.bullet", isOn: showsQueue, label: String(localized: "Up Next")) {
                showsQueue.toggle()
            }
            .popover(isPresented: $showsQueue, arrowEdge: .top) {
                QueueList(playback: playback, content: session.content)
            }
        }
    }

    private var repeatLabel: String {
        switch playback.repeatMode {
        case .off: String(localized: "Repeat: Off")
        case .all: String(localized: "Repeat: All")
        case .one: String(localized: "Repeat: One")
        }
    }
}

private struct SpinningDisc: View {
    let track: TrackRow
    let playback: Playback
    let covers: CoverArtCache
    let glow: Color?
    let isLoading: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let diameter: CGFloat = 40
    private static let hole: CGFloat = 7
    private static let secondsPerTurn = 12.0
    private static let glowSpread: CGFloat = 10
    private static let glowOpacity = 0.55

    var body: some View {
        let isPlaying = playback.isPlaying
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion || !playback.isPositionRunning)) { context in
            disc
                .rotationEffect(.degrees(reduceMotion ? 0 : angle(at: context.date)))
        }
        .frame(width: Self.diameter, height: Self.diameter)
        .background {
            Circle()
                .fill(glow ?? .clear)
                .frame(width: Self.diameter + Self.glowSpread, height: Self.diameter + Self.glowSpread)
                .blur(radius: Self.glowSpread)
                .opacity(isPlaying && !isLoading ? Self.glowOpacity : 0)
                .animation(Motion.standard, value: isPlaying)
                .animation(Motion.standard, value: glow)
        }
        .opacity(isLoading ? 0.55 : 1)
        .overlay {
            if isLoading {
                LoadingRing()
                    .frame(width: Self.diameter + Spacing.xs, height: Self.diameter + Spacing.xs)
                    .transition(.opacity)
            }
        }
        .accessibilityHidden(true)
    }

    private var disc: some View {
        CoverView(id: track.coverArt, size: .thumbnail, covers: covers)
            .frame(width: Self.diameter, height: Self.diameter)
            .clipShape(.circle)
            .overlay {
                Circle()
                    .strokeBorder(.primary.opacity(0.12), lineWidth: Stroke.hairline)
            }
            .overlay {
                Circle()
                    .fill(.background)
                    .frame(width: Self.hole, height: Self.hole)
                    .overlay { Circle().strokeBorder(.primary.opacity(0.2), lineWidth: Stroke.hairline) }
            }
    }

    private func angle(at date: Date) -> Double {
        (playback.position(at: date) / Self.secondsPerTurn).truncatingRemainder(dividingBy: 1) * 360
    }
}

private struct BarButton: View {
    let title: String
    let systemImage: String
    let size: CGFloat
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    init(_ title: String, systemImage: String, size: CGFloat, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.size = size
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size + Spacing.m, height: size + Spacing.xs)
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

private struct BarToggle: View {
    let systemImage: String
    let isOn: Bool
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 22)
                .background(isOn ? Palette.selectedFill : .clear, in: .capsule)
                .opacity(isOn ? 1 : 0.55)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct VolumeSlider: View {
    let playback: Playback

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "speaker.fill")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Slider(value: Binding(get: { playback.volume }, set: { playback.setVolume($0) })) {
                Text("Volume")
            }
            .labelsHidden()
            .controlSize(.mini)
            .frame(width: 84)
            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 9))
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

private struct LoadingRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.1) / 1.1
            Circle()
                .trim(from: 0, to: reduceMotion ? 1 : 0.32)
                .stroke(
                    AngularGradient(colors: [.primary.opacity(0), .primary.opacity(0.9)], center: .center,
                                    startAngle: .zero, endAngle: .degrees(115)),
                    style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
                )
                .rotationEffect(.degrees(reduceMotion ? 0 : turn * 360))
                .opacity(reduceMotion ? 0.35 : 1)
        }
        .allowsHitTesting(false)
    }
}

struct StatusBarAnchorKey: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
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
}
#endif
