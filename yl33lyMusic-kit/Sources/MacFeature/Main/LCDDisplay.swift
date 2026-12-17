#if os(macOS)
import AudioEngine
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct LCDDisplay: View {
    let width: CGFloat
    let session: AppModel.Session
    let tint: CoverTint

    @Environment(AppModel.self) private var app
    @State private var showsLoading = false

    static let minimumWidth: CGFloat = 180

    var body: some View {
        let shape = Capsule()
        let palette = tint.palette
        let isPlaying = session.playback.isPlaying && session.playback.track != nil
        content
            .foregroundStyle(.primary)
            .frame(width: width, height: LCD.height)
            .background {
                LiquidOrbs(palette: palette, isAnimated: isPlaying)
                    .opacity(palette.isColorful ? 0.22 : 0)
                    .clipShape(shape)
            }
            .glassEffect(.regular.tint(palette.base.opacity(palette.isColorful ? 0.12 : 0)), in: shape)
            .overlay {
                GlowOutline(shape: shape, palette: palette, isAnimated: isPlaying, intensity: isPlaying ? 1 : 0.5)
                    .opacity(palette.isColorful ? 1 : 0)
            }
            .padding(.vertical, 4)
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
        if let text = playback.notice {
            message(String(localized: "Unable to Play"), text)
        } else if let track = playback.track {
            NowPlaying(track: track, playback: playback, session: session, width: width, isLoading: showsLoading)
        } else if let progress = app.syncProgress {
            VStack(spacing: 2) {
                Text("Syncing Library")
                    .font(.system(size: 12, weight: .semibold))
                Text(progress.label)
                    .font(.system(size: 10.5))
                    .monospacedDigit()
                    .opacity(0.8)
                LCDProgressBar(fraction: progress.fraction)
                    .frame(width: min(220, width - 40))
            }
            .lineLimit(1)
            .padding(.horizontal, 18)
            .accessibilityElement(children: .combine)
        } else if let notice {
            message(notice.title, notice.detail)
        } else {
            Image(systemName: "music.note")
                .font(.system(size: 20, weight: .semibold))
                .opacity(0.75)
                .accessibilityLabel("Not Playing")
        }
    }

    private func message(_ title: String, _ detail: String) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
            Text(detail)
                .font(.system(size: 10.5))
                .opacity(0.8)
        }
        .lineLimit(1)
        .padding(.horizontal, 18)
        .help(detail)
        .accessibilityElement(children: .combine)
    }

    private var notice: (title: String, detail: String)? {
        switch app.connection {
        case .offline:
            (String(localized: "Server Unreachable"), String(localized: "Showing the library as of the last sync."))
        case .unauthorized:
            (String(localized: "Sign-In Failed"), String(localized: "Enter the password again under “Server”."))
        case .online, .unknown:
            app.syncError.map { (String(localized: "Sync Failed"), $0) }
        }
    }
}

struct NowPlayingSubtitle: View {
    let track: TrackRow
    let openArtist: (String) -> Void

    var body: some View {
        HStack(spacing: 0) {
            if track.artistCredits.isEmpty {
                Text(track.artist)
            } else {
                ArtistLinks(track.artistCredits) { openArtist($0.key) }
            }
            if !track.album.isEmpty {
                Text(verbatim: hasArtist ? " — " + track.album : track.album)
            }
        }
        .lineLimit(1)
    }

    private var hasArtist: Bool { !track.artistCredits.isEmpty || !track.artist.isEmpty }
}

private struct NowPlaying: View {
    let track: TrackRow
    let playback: Playback
    let session: AppModel.Session
    let width: CGFloat
    let isLoading: Bool

    @AppStorage(SettingsKey.lcdShowsRemaining) private var showsRemaining = true
    @State private var showsQueue = false
    @Environment(\.openLibraryPage) private var openPage

    var body: some View {
        HStack(spacing: 6) {
            CoverView(id: track.coverArt, size: .thumbnail, covers: session.covers)
                .frame(width: LCD.cover, height: LCD.cover)
                .clipShape(.circle)
                .opacity(isLoading ? 0.55 : 1)
                .overlay {
                    if isLoading {
                        LoadingRing()
                            .frame(width: LCD.cover + 4, height: LCD.cover + 4)
                            .transition(.opacity)
                    }
                }
                .accessibilityHidden(true)

            VStack(spacing: 0) {
                Text(track.title)
                    .font(.system(size: 12, weight: .semibold))
                subtitle
                    .font(.system(size: 10.5))
                    .opacity(0.8)
                TimelineView(.animation(minimumInterval: 0.25, paused: !playback.isPositionRunning)) { context in
                    timeRow(at: playback.position(at: context.date))
                }
                .font(.system(size: 9.5))
                .monospacedDigit()
            }
            .lineLimit(1)
            .padding(.vertical, 3)
            .frame(maxWidth: .infinity)

            if width >= 300 {
                modes
            }
        }
        .padding(.leading, LCD.inset)
        .padding(.trailing, width >= 300 ? LCD.inset + 4 : LCD.height / 2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isLoading ? String(localized: "Loading") : String(localized: "Now Playing"))
    }

    private var subtitle: some View {
        NowPlayingSubtitle(track: track) { key in
            if let openPage {
                openPage(.artist(key))
            } else {
                session.playlists.reveal = BrowserSelection(artistKey: key)
                session.playlists.selection = .music
            }
        }
    }

    private func timeRow(at position: TimeInterval) -> some View {
        let trailing = trailingTime(at: position)
        return HStack(spacing: 4) {
            Text(Formats.trackTime(seconds: Int(position)))
                .frame(minWidth: 26, alignment: .trailing)
                .accessibilityHidden(true)
            Scrubber(
                position: position, duration: playback.duration,
                downloaded: playback.downloaded, ink: .labelColor
            ) { playback.seek(to: $0) }
            Button(trailing) { showsRemaining.toggle() }
                .buttonStyle(.plain)
                .frame(minWidth: 30, alignment: .leading)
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
        HStack(spacing: 1) {
            LCDToggle(systemImage: "shuffle", isOn: playback.isShuffled, label: String(localized: "Shuffle")) {
                playback.setShuffled(!playback.isShuffled)
            }
            LCDToggle(
                systemImage: playback.repeatMode == .one ? "repeat.1" : "repeat",
                isOn: playback.repeatMode != .off, label: repeatLabel
            ) {
                playback.cycleRepeatMode()
            }
            LCDToggle(systemImage: "list.bullet", isOn: showsQueue, label: String(localized: "Up Next")) {
                showsQueue.toggle()
            }
            .popover(isPresented: $showsQueue, arrowEdge: .bottom) {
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

private struct LCDToggle: View {
    let systemImage: String
    let isOn: Bool
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 20, height: 18)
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

private enum LCD {
    static let height: CGFloat = 44
    static let inset: CGFloat = 4
    static var cover: CGFloat { height - 2 * inset }
}

private struct LCDProgressBar: View {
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
#endif

