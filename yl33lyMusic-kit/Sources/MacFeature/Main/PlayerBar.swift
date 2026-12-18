#if os(macOS)
import AudioEngine
import DesignSystem
import LibraryStore
import NavidromeKit
import yl33lyMusicCore
import SwiftUI
import Tokens

struct PlayerBar: View {
    let session: AppModel.Session
    let smartLists: SmartLists
    let pages: LibraryPageStack

    @Environment(AppModel.self) private var app
    @State private var showsLoading = false
    @State private var width: CGFloat = 0

    static let height: CGFloat = 72
    static let artwork: CGFloat = 48
    static let inset = Spacing.m
    static let timeWidth: CGFloat = 36
    static let timeFont = Font.system(size: 10, weight: .medium).monospacedDigit()
    static let volumeMinimumWidth: CGFloat = 640
    private static let widthStep: CGFloat = 40

    private var isLoading: Bool {
        session.radio.isActive ? session.radio.status == .loading : session.playback.status == .loading
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
            .overlay(alignment: .bottom) { Divider() }
            .onGeometryChange(for: CGFloat.self) { ($0.size.width / Self.widthStep).rounded(.down) * Self.widthStep } action: {
                width = $0
            }
            .task(id: isLoading) {
                guard isLoading else {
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
        if let station = session.radio.station {
            RadioNowPlaying(
                station: station, radio: session.radio, playback: playback,
                width: width, isLoading: showsLoading
            )
        } else if let track = playback.track {
            NowPlaying(
                track: track, playback: playback, session: session, smartLists: smartLists, pages: pages,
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
        } else {
            IdlePlayer(playback: playback, width: width)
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
    var context: PlayingContext?
    var openContext: (() -> Void)?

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
            if let context {
                Text(verbatim: " · ")
                    .layoutPriority(1)
                if let openContext {
                    HoverLink(title: context.title, systemImage: context.systemImage, hint: String(localized: "Show Playlist"), action: openContext)
                        .layoutPriority(1)
                } else {
                    Label(context.title, systemImage: context.systemImage)
                }
            }
        }
        .lineLimit(1)
    }

    private var hasArtist: Bool { !track.artistCredits.isEmpty || !track.artist.isEmpty }
}

private struct HoverLink: View {
    let title: String
    var systemImage: String?
    let hint: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            if let systemImage {
                Text("\(Image(systemName: systemImage)) \(title)")
                    .underline(isHovered)
            } else {
                Text(title)
                    .underline(isHovered)
            }
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .pointerStyle(.link)
        .accessibilityHint(hint)
    }
}

private struct BarZones<Leading: View, Center: View, Trailing: View>: View {
    let width: CGFloat
    let isLoading: Bool
    let leading: Leading
    let center: Center
    let trailing: Trailing

    private static var centerMinimum: CGFloat { 280 }
    private static var centerMaximum: CGFloat { 460 }
    private static var centerShare: CGFloat { 0.4 }

    init(
        width: CGFloat, isLoading: Bool,
        @ViewBuilder leading: () -> Leading,
        @ViewBuilder center: () -> Center,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.width = width
        self.isLoading = isLoading
        self.leading = leading()
        self.center = center()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: Spacing.l) {
            leading
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            center
                .frame(width: min(Self.centerMaximum, max(Self.centerMinimum, width * Self.centerShare)))
            trailing
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, PlayerBar.inset)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(isLoading ? String(localized: "Loading") : String(localized: "Now Playing"))
    }
}

private struct BarTitle<Subtitle: View>: View {
    let title: String
    let subtitle: Subtitle

    init(_ title: String, @ViewBuilder subtitle: () -> Subtitle) {
        self.title = title
        self.subtitle = subtitle()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
            subtitle
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
    }
}

private struct IdlePlayer: View {
    let playback: Playback
    let width: CGFloat

    private static let glyph: CGFloat = 18

    var body: some View {
        BarZones(width: width, isLoading: false) {
            HStack(spacing: Spacing.m) {
                BarArtwork(isLoading: false) {
                    Rectangle()
                        .fill(.quaternary)
                        .overlay {
                            Image(systemName: "music.note")
                                .font(.system(size: Self.glyph, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                }
                Text("Not Playing")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        } center: {
            HStack(spacing: Spacing.s) {
                BarButton(String(localized: "Previous"), systemImage: "backward.fill") {}
                    .disabled(true)
                BarButton(String(localized: "Play"), systemImage: "play.fill", isPrimary: true) {
                    playback.togglePlayPause()
                }
                .help(String(localized: "Play"))
                BarButton(String(localized: "Next"), systemImage: "forward.fill") {}
                    .disabled(true)
            }
        } trailing: {
            if width >= PlayerBar.volumeMinimumWidth {
                VolumeSlider(playback: playback)
            }
        }
    }
}

private struct NowPlaying: View {
    let track: TrackRow
    let playback: Playback
    let session: AppModel.Session
    let smartLists: SmartLists
    let pages: LibraryPageStack
    let width: CGFloat
    let isLoading: Bool

    @AppStorage(SettingsKey.lcdShowsRemaining) private var showsRemaining = true

    var body: some View {
        BarZones(width: width, isLoading: isLoading) {
            HStack(spacing: Spacing.m) {
                let context = PlayingContext.current(in: session, smartLists: smartLists)
                Button {
                    PlayingContext.open(in: session, smartLists: smartLists, pages: pages)
                } label: {
                    BarArtwork(isLoading: isLoading) {
                        CoverView(id: track.coverArt, size: .thumbnail, covers: session.covers)
                    }
                }
                .buttonStyle(.plain)
                .pointerStyle(.link)
                .help(context.map { String(localized: "Show \($0.title)") } ?? String(localized: "Show \(track.album)"))
                .accessibilityLabel(context.map { String(localized: "Show \($0.title)") } ?? String(localized: "Show \(track.album)"))
                BarTitle(track.title) {
                    NowPlayingSubtitle(
                        track: track,
                        openArtist: { pages.open(.artist($0)) },
                        openAlbum: { pages.open(.album($0)) },
                        context: context,
                        openContext: {
                            pages.reset()
                            if let context { session.playlists.selection = context.item }
                        }
                    )
                }
            }
        } center: {
            VStack(spacing: Spacing.xxs) {
                transport
                TimelineView(.animation(minimumInterval: 0.25, paused: !playback.isPositionRunning)) { context in
                    timeRow(at: playback.position(at: context.date))
                }
            }
        } trailing: {
            if width >= PlayerBar.volumeMinimumWidth {
                VolumeSlider(playback: playback)
            }
        }
    }

    private var transport: some View {
        HStack(spacing: Spacing.s) {
            BarButton(String(localized: "Previous"), systemImage: "backward.fill") {
                playback.previous()
            }
            .help("Go to the beginning of the song; at the beginning, go to the previous song")
            BarButton(
                playback.isPlaying ? String(localized: "Pause") : String(localized: "Play"),
                systemImage: playback.isPlaying ? "pause.fill" : "play.fill", isPrimary: true
            ) {
                playback.togglePlayPause()
            }
            .help(playback.isPlaying ? String(localized: "Pause") : String(localized: "Play"))
            BarButton(String(localized: "Next"), systemImage: "forward.fill") {
                playback.next()
            }
            .help("Next")
        }
    }

    private func timeRow(at position: TimeInterval) -> some View {
        let trailing = trailingTime(at: position)
        return HStack(spacing: Spacing.xs) {
            Text(Formats.trackTime(seconds: Int(position)))
                .frame(minWidth: PlayerBar.timeWidth, alignment: .trailing)
                .accessibilityHidden(true)
            Scrubber(
                position: position, duration: playback.duration,
                downloaded: playback.downloaded, ink: .labelColor, isAccent: false, isLoading: isLoading
            ) { playback.seek(to: $0) }
            .fixedSize(horizontal: false, vertical: true)
            Button {
                showsRemaining.toggle()
            } label: {
                Text(trailing)
                    .frame(minWidth: PlayerBar.timeWidth, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Click to switch between remaining time and total duration")
            .accessibilityLabel(timeLabel(trailing))
        }
        .font(PlayerBar.timeFont)
        .foregroundStyle(.secondary)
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

private struct RadioNowPlaying: View {
    let station: InternetRadioStation
    let radio: RadioPlayer
    let playback: Playback
    let width: CGFloat
    let isLoading: Bool

    var body: some View {
        BarZones(width: width, isLoading: isLoading) {
            HStack(spacing: Spacing.m) {
                BarArtwork(isLoading: isLoading) {
                    StationArtworkImage(name: station.name, image: radio.stationImage)
                }
                BarTitle(station.name) {
                    Text(radio.streamTitle ?? radio.statusText)
                        .contentTransition(.opacity)
                        .animation(Motion.standard, value: radio.streamTitle)
                }
            }
        } center: {
            VStack(spacing: Spacing.xxs) {
                transport
                LiveTrack(status: radio.status, statusText: radio.statusText, isLoading: isLoading)
            }
        } trailing: {
            HStack(spacing: Spacing.m) {
                if width >= PlayerBar.volumeMinimumWidth {
                    VolumeSlider(playback: playback)
                }
                BarButton(String(localized: "Stop"), systemImage: "stop.fill") {
                    radio.stop()
                }
                .help("Stop")
            }
        }
    }

    private var transport: some View {
        HStack(spacing: Spacing.s) {
            BarButton(String(localized: "Previous Station"), systemImage: "backward.fill") {
                radio.playAdjacentStation(by: -1)
            }
            .help("Previous Station")
            .disabled(!radio.canSwitchStations)
            BarButton(
                radio.isPlaying ? String(localized: "Pause") : String(localized: "Play"),
                systemImage: radio.isPlaying ? "pause.fill" : "play.fill", isPrimary: true
            ) {
                radio.togglePlayPause()
            }
            .help(radio.isPlaying ? String(localized: "Pause") : String(localized: "Play"))
            BarButton(String(localized: "Next Station"), systemImage: "forward.fill") {
                radio.playAdjacentStation(by: 1)
            }
            .help("Next Station")
            .disabled(!radio.canSwitchStations)
        }
    }
}

private struct LiveTrack: View {
    let status: RadioPlayer.Status
    let statusText: String
    let isLoading: Bool

    private static let levelWidth: CGFloat = 11
    private static let levelHeight: CGFloat = 8
    private static let labelTracking: CGFloat = 0.6
    private static let liveFill = 0.85

    var body: some View {
        let isLive = status == .playing
        HStack(spacing: Spacing.xs) {
            LiveLevelIndicator(isAnimating: isLive)
                .frame(width: Self.levelWidth, height: Self.levelHeight)
                .foregroundStyle(isLive ? Palette.accent : Color.secondary)
                .frame(minWidth: PlayerBar.timeWidth, alignment: .trailing)
            Capsule()
                .fill(isLive ? Color.primary.opacity(Self.liveFill) : Palette.selectedFill)
                .overlay { if isLoading { LiveSweep() } }
                .clipShape(.capsule)
                .frame(height: ScrubberControl.restingHeight)
                .padding(.horizontal, ScrubberControl.knobSize / 2)
            Text("Live")
                .textCase(.uppercase)
                .tracking(Self.labelTracking)
                .foregroundStyle(isLive ? Palette.accent : Color.secondary)
                .frame(minWidth: PlayerBar.timeWidth, alignment: .leading)
        }
        .font(PlayerBar.timeFont.weight(.semibold))
        .animation(Motion.standard, value: isLive)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(statusText)
    }
}

private struct BarArtwork<Content: View>: View {
    let isLoading: Bool
    let content: Content

    private static var loadingOpacity: Double { 0.55 }

    init(isLoading: Bool, @ViewBuilder content: () -> Content) {
        self.isLoading = isLoading
        self.content = content()
    }

    var body: some View {
        content
            .frame(width: PlayerBar.artwork, height: PlayerBar.artwork)
            .clipShape(.rect(cornerRadius: Radius.thumbnail))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.thumbnail)
                    .strokeBorder(.primary.opacity(0.12), lineWidth: Stroke.hairline)
            }
            .opacity(isLoading ? Self.loadingOpacity : 1)
            .overlay {
                if isLoading {
                    ProgressView()
                        .controlSize(.small)
                        .transition(.opacity)
                }
            }
            .elevation(.tile)
            .accessibilityHidden(true)
    }
}

private struct BarButton: View {
    private static let symbolSpeed = 2.5
    private static let secondarySymbol: CGFloat = 13
    private static let secondaryDiameter: CGFloat = 28
    private static let primarySymbol: CGFloat = 19
    private static let primaryDiameter: CGFloat = 34

    let title: String
    let systemImage: String
    let isPrimary: Bool
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    init(
        _ title: String, systemImage: String, isPrimary: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.isPrimary = isPrimary
        self.action = action
    }

    var body: some View {
        let diameter = isPrimary ? Self.primaryDiameter : Self.secondaryDiameter
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(.system(size: isPrimary ? Self.primarySymbol : Self.secondarySymbol, weight: .semibold))
                .contentTransition(.symbolEffect(.replace, options: .speed(Self.symbolSpeed)))
                .frame(width: diameter, height: diameter)
                .background(isHovered && isEnabled ? Palette.hoverFill : .clear, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(PressStyle())
        .foregroundStyle(isEnabled ? .primary : .tertiary)
        .onHover { isHovered = $0 }
        .animation(Motion.quick, value: isHovered)
        .allowsWindowActivationEvents(true)
        .accessibilityLabel(Text(title))
    }
}

private struct PressStyle: ButtonStyle {
    private static let pressedScale = 0.9

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? Self.pressedScale : 1)
            .animation(Motion.quick, value: configuration.isPressed)
    }
}

private struct LiveSweep: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation) { context in
            let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.period) / Self.period
            GeometryReader { proxy in
                let band = proxy.size.width * Self.bandFraction
                if reduceMotion {
                    Rectangle().fill(.primary.opacity(Self.peak * (0.5 + 0.5 * sin(phase * 2 * .pi))))
                } else {
                    LinearGradient(
                        stops: [
                            .init(color: .primary.opacity(0), location: 0),
                            .init(color: .primary.opacity(Self.peak), location: 0.7),
                            .init(color: .primary.opacity(0), location: 1),
                        ],
                        startPoint: .leading, endPoint: .trailing
                    )
                    .frame(width: band)
                    .offset(x: -band + (proxy.size.width + band) * Self.ease(phase))
                }
            }
        }
        .allowsHitTesting(false)
    }

    private static func ease(_ t: Double) -> Double {
        t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    private static let period: Double = 1.4
    private static let bandFraction: CGFloat = 0.45
    private static let peak = 0.55
}

private struct VolumeSlider: View {
    let playback: Playback

    @State private var isHovered = false
    @State private var isDragging = false

    private static let width: CGFloat = 88
    private static let icon: CGFloat = 10

    var body: some View {
        HStack(spacing: Spacing.s) {
            speaker("speaker.fill")
            track
            speaker("speaker.wave.3.fill")
        }
    }

    private func speaker(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .font(.system(size: Self.icon))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }

    private var track: some View {
        let isActive = isHovered || isDragging
        let knob = ScrubberControl.knobSize
        let height = isActive ? ScrubberControl.activeHeight : ScrubberControl.restingHeight
        return GeometryReader { proxy in
            let length = max(1, proxy.size.width - knob)
            let level = CGFloat(min(max(playback.volume, 0), 1))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Palette.selectedFill)
                    .frame(width: length, height: height)
                Capsule()
                    .fill(Palette.accent)
                    .frame(width: length * level, height: height)
                Circle()
                    .fill(.white)
                    .overlay { Circle().strokeBorder(.black.opacity(0.14), lineWidth: Stroke.hairline) }
                    .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
                    .frame(width: knob, height: knob)
                    .scaleEffect(isActive ? 1 : 0)
                    .offset(x: length * level - knob / 2)
            }
            .padding(.horizontal, knob / 2)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        isDragging = true
                        playback.setVolume(Double((value.location.x - knob / 2) / length))
                    }
                    .onEnded { _ in isDragging = false }
            )
        }
        .frame(width: Self.width, height: knob)
        .onHover { isHovered = $0 }
        .animation(Motion.quick, value: isActive)
        .accessibilityRepresentation {
            Slider(value: Binding(get: { playback.volume }, set: { playback.setVolume($0) })) {
                Text("Volume")
            }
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

#endif
