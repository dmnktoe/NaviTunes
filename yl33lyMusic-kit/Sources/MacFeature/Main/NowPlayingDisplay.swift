#if os(macOS)
import AudioEngine
import DesignSystem
import LibraryStore
import NavidromeKit
import yl33lyMusicCore
import SwiftUI
import Tokens

@Observable
final class LiveWidth {
    private(set) var displayWidth: CGFloat = 148
    private(set) var volumeWidth: CGFloat = 40
    private(set) var homeColumns = HomeView.Columns(width: 0)

    @ObservationIgnored var isResizing = false
    @ObservationIgnored private var lastWidth: CGFloat = 0

    func update(_ width: CGFloat) {
        guard width > 0 else { return }
        lastWidth = width
        guard !isResizing else { return }
        let volume = min(88, max(40, (width - 735) * 0.22 + 40)).rounded(.down)
        let display = min(520, width * 0.38, max(148, width - 530 - (volume - 40))).rounded(.down)
        if displayWidth != display { displayWidth = display }
        if volumeWidth != volume { volumeWidth = volume }
        let columns = HomeView.Columns(width: width)
        if homeColumns != columns { homeColumns = columns }
    }

    func finishResize() {
        isResizing = false
        update(lastWidth)
    }
}

struct PlayerToolbar: ToolbarContent {
    let session: AppModel.Session
    let smartLists: SmartLists
    let pages: LibraryPageStack
    let liveWidth: LiveWidth

    @State private var showsQueue = false

    var body: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            HStack(spacing: Spacing.m) {
                HStack(spacing: 0) {
                    previousButton
                    playButton
                    nextButton
                }
                .buttonStyle(PlayerToolbarButtonStyle())
                .padding(.horizontal, Spacing.xxs)
                .glassEffect(.regular, in: .capsule)

                NowPlayingDisplay(session: session, smartLists: smartLists, pages: pages)
                    .modifier(PlaybackDisplayWidth(layout: liveWidth))

                HStack(spacing: 0) {
                    volumeSlider
                    shuffleToggle
                    repeatToggle
                    queueButton
                }
                .buttonStyle(PlayerToolbarButtonStyle())
                .padding(.horizontal, Spacing.xxs)
                .glassEffect(.regular, in: .capsule)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .sharedBackgroundVisibility(.hidden)
        .visibilityPriority(.high)
    }

    private var queueButton: some View {
        Button {
            showsQueue.toggle()
        } label: {
            Label("Up Next", systemImage: "list.bullet")
                .labelStyle(.iconOnly)
        }
        .help("Up Next")
        .popover(isPresented: $showsQueue, arrowEdge: .bottom) {
            QueueList(playback: session.playback, content: session.content)
        }
    }

    private struct PlayerToolbarButtonStyle: ButtonStyle {
        @Environment(\.isEnabled) private var isEnabled

        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .labelStyle(.iconOnly)
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 34, height: NowPlayingDisplay.height)
                .background {
                    if configuration.isPressed {
                        Capsule().fill(.primary.opacity(0.10))
                    }
                }
                .opacity(isEnabled ? 1 : 0.4)
                .contentShape(.rect)
        }
    }

    private struct PlaybackDisplayWidth: ViewModifier {
        let layout: LiveWidth

        func body(content: Content) -> some View {
            content.frame(width: layout.displayWidth)
                .animation(nil, value: layout.displayWidth)
        }
    }

    private var volumeSlider: some View {
        VolumeSlider(playback: session.playback, layout: liveWidth)
            .equatable()
            .fixedSize(horizontal: true, vertical: false)
            .padding(.horizontal, Spacing.s)
    }

    private var shuffleToggle: some View {
        let playback = session.playback
        return modeButton("Shuffle", systemImage: "shuffle", isOn: playback.isShuffled) {
            playback.setShuffled(!playback.isShuffled)
        }
        .help("Shuffle")
    }

    private var repeatToggle: some View {
        let playback = session.playback
        return modeButton(
            "Repeat", systemImage: playback.repeatMode == .one ? "repeat.1" : "repeat", isOn: playback.repeatMode != .off
        ) {
            playback.cycleRepeatMode()
        }
        .help(Self.repeatLabel(playback.repeatMode))
        .accessibilityValue(Self.repeatLabel(playback.repeatMode))
    }

    private func modeButton(
        _ title: LocalizedStringKey, systemImage: String, isOn: Bool, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            let label = Label(title, systemImage: systemImage).labelStyle(.iconOnly)
            if isOn {
                label.foregroundStyle(.tint)
            } else {
                label
            }
        }
        .disabled(isRadio)
        .accessibilityAddTraits(isOn ? [.isToggle, .isSelected] : .isToggle)
    }

    private static func repeatLabel(_ mode: Playback.Queue.RepeatMode) -> String {
        switch mode {
        case .off: String(localized: "Repeat: Off")
        case .all: String(localized: "Repeat: All")
        case .one: String(localized: "Repeat: One")
        }
    }

    private var isRadio: Bool { session.radio.station != nil }

    private var previousButton: some View {
        Button {
            if isRadio { session.radio.playAdjacentStation(by: -1) } else { session.playback.previous() }
        } label: {
            Label(isRadio ? String(localized: "Previous Station") : String(localized: "Previous"), systemImage: "backward.fill")
        }
        .disabled(isRadio ? !session.radio.canSwitchStations : session.playback.track == nil)
        .help(
            isRadio
                ? String(localized: "Previous Station")
                : String(localized: "Go to the beginning of the song; at the beginning, go to the previous song")
        )
    }

    private var playButton: some View {
        let isPlaying = isRadio ? session.radio.isPlaying : session.playback.isPlaying
        let title = isPlaying ? String(localized: "Pause") : String(localized: "Play")
        return Button {
            if isRadio { session.radio.togglePlayPause() } else { session.playback.togglePlayPause() }
        } label: {
            PlayPauseIcon(isPlaying: isPlaying)
                .accessibilityLabel(title)
        }
        .help(title)
    }

    private var nextButton: some View {
        Button {
            if isRadio { session.radio.playAdjacentStation(by: 1) } else { session.playback.next() }
        } label: {
            Label(isRadio ? String(localized: "Next Station") : String(localized: "Next"), systemImage: "forward.fill")
        }
        .disabled(isRadio ? !session.radio.canSwitchStations : session.playback.track == nil)
        .help(isRadio ? String(localized: "Next Station") : String(localized: "Next"))
    }
}

struct NowPlayingDisplay: View {
    let session: AppModel.Session
    let smartLists: SmartLists
    let pages: LibraryPageStack

    @Environment(AppModel.self) private var app
    @State private var tint = CoverTint()
    @State private var showsLoading = false
    @State private var isHovered = false

    static let height: CGFloat = 36
    static let inset: CGFloat = 4
    static let artworkSide = height - 2 * inset
    static let artworkShape = RoundedRectangle(cornerRadius: artworkRadius, style: .continuous)
    private static let artworkRadius: CGFloat = 12
    static let timeWidth: CGFloat = 32
    static let timeFont = Font.system(size: 9, weight: .medium).monospacedDigit()
    static let titleFont = Font.system(size: 11, weight: .semibold)
    static let subtitleFont = Font.system(size: 10)
    static let glyph: CGFloat = 12
    private static let tintOpacity = 0.14

    private var isLoading: Bool {
        session.radio.isActive ? session.radio.status == .loading : session.playback.status == .loading
    }

    private var coverID: String? {
        session.radio.station == nil ? session.playback.track?.coverArt : nil
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .frame(height: Self.height)
            .glassEffect(.regular.tint(tint.palette.isColorful ? tint.palette.accent.opacity(Self.tintOpacity) : .clear), in: .capsule)
            .onHover { isHovered = $0 }
            .animation(Motion.standard, value: tint.palette)
            .task(id: coverID) {
                await tint.update(coverID: coverID, covers: session.covers)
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
            .accessibilityElement(children: .contain)
            .accessibilityLabel(showsLoading ? String(localized: "Loading") : String(localized: "Now Playing"))
    }

    @ViewBuilder
    private var content: some View {
        let playback = session.playback
        if let station = session.radio.station {
            RadioDisplay(station: station, radio: session.radio, isLoading: showsLoading)
        } else if let track = playback.track {
            TrackDisplay(
                track: track, playback: playback, session: session, smartLists: smartLists, pages: pages,
                isLoading: showsLoading, isHovered: isHovered, levelTint: tint.palette.isColorful ? tint.palette.accent : nil
            )
        } else if let progress = app.syncProgress {
            DisplayRow {
                PlaceholderArtwork()
            } center: {
                VStack(spacing: 0) {
                    DisplayTitle(String(localized: "Syncing Library")) {
                        Text(progress.label)
                            .monospacedDigit()
                    }
                    SyncProgressBar(fraction: progress.fraction)
                        .padding(.horizontal, Self.timeWidth)
                }
            }
            .accessibilityElement(children: .combine)
        } else if let notice = Self.notice(app) {
            DisplayRow {
                PlaceholderArtwork()
            } center: {
                DisplayTitle(notice.title) {
                    Text(notice.detail)
                }
            }
            .help(notice.detail)
            .accessibilityElement(children: .combine)
        } else {
            DisplayRow {
                PlaceholderArtwork()
            } center: {
                DisplayTitle(String(localized: "Not Playing")) {
                    Text(verbatim: "yl33ly Music")
                }
            }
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


private struct DisplayRow<Artwork: View, Center: View, Accessory: View>: View {
    let artwork: Artwork
    let center: Center
    let accessory: Accessory

    init(@ViewBuilder artwork: () -> Artwork, @ViewBuilder center: () -> Center, @ViewBuilder accessory: () -> Accessory) {
        self.artwork = artwork()
        self.center = center()
        self.accessory = accessory()
    }

    var body: some View {
        HStack(spacing: Spacing.s) {
            artwork
                .frame(width: NowPlayingDisplay.artworkSide, height: NowPlayingDisplay.artworkSide)
                .clipShape(NowPlayingDisplay.artworkShape)
                .overlay {
                    NowPlayingDisplay.artworkShape.strokeBorder(.primary.opacity(0.1), lineWidth: Stroke.hairline)
                }
            center
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            accessory
                .frame(width: NowPlayingDisplay.artworkSide, height: NowPlayingDisplay.artworkSide)
        }
        .padding(.horizontal, NowPlayingDisplay.inset)
    }
}

extension DisplayRow where Accessory == Color {
    init(@ViewBuilder artwork: () -> Artwork, @ViewBuilder center: () -> Center) {
        self.init(artwork: artwork, center: center) { Color.clear }
    }
}

private struct DisplayTitle<Subtitle: View>: View {
    let title: String
    let subtitle: Subtitle

    init(_ title: String, @ViewBuilder subtitle: () -> Subtitle) {
        self.title = title
        self.subtitle = subtitle()
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(NowPlayingDisplay.titleFont)
            subtitle
                .font(NowPlayingDisplay.subtitleFont)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity)
    }
}

private struct PlaceholderArtwork: View {
    var body: some View {
        Rectangle()
            .fill(.quaternary)
            .overlay {
                Image(systemName: "music.note")
                    .font(.system(size: NowPlayingDisplay.glyph, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .accessibilityHidden(true)
    }
}

private struct DisplayArtwork<Content: View>: View {
    let isLoading: Bool
    let content: Content

    private static var loadingOpacity: Double { 0.55 }

    init(isLoading: Bool, @ViewBuilder content: () -> Content) {
        self.isLoading = isLoading
        self.content = content()
    }

    var body: some View {
        content
            .opacity(isLoading ? Self.loadingOpacity : 1)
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

private struct TrackDisplay: View {
    let track: TrackRow
    let playback: Playback
    let session: AppModel.Session
    let smartLists: SmartLists
    let pages: LibraryPageStack
    let isLoading: Bool
    let isHovered: Bool
    let levelTint: Color?

    @AppStorage(SettingsKey.showsRemainingTime) private var showsRemaining = true

    private static let levelWidth: CGFloat = 12
    private static let levelHeight: CGFloat = 10
    private static let titleHeight: CGFloat = 14
    private static let subtitleHeight: CGFloat = 12
    private static let scrubberHeight: CGFloat = 6

    var body: some View {
        let context = PlayingContext.current(in: session, smartLists: smartLists)
        DisplayRow {
            Button {
                PlayingContext.open(in: session, smartLists: smartLists, pages: pages)
            } label: {
                DisplayArtwork(isLoading: isLoading) {
                    CoverView(id: track.coverArt, size: .thumbnail, covers: session.covers)
                }
            }
            .buttonStyle(.plain)
            .pointerStyle(.link)
            .help(context.map { String(localized: "Show \($0.title)") } ?? String(localized: "Show \(track.album)"))
            .accessibilityLabel(context.map { String(localized: "Show \($0.title)") } ?? String(localized: "Show \(track.album)"))
        } center: {
            VStack(spacing: 0) {
                Text(track.title)
                    .font(NowPlayingDisplay.titleFont)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.titleHeight)
                TimelineView(.animation(minimumInterval: 0.25, paused: !playback.isPositionRunning)) { timeline in
                    let position = playback.position(at: timeline.date)
                    VStack(spacing: 0) {
                        HStack(spacing: Spacing.xs) {
                            elapsedTime(at: position)
                            NowPlayingSubtitle(
                                track: track,
                                openArtist: { pages.open(.artist($0)) },
                                openAlbum: { pages.open(.album($0)) },
                                context: context,
                                openContext: {
                                    if let context { pages.visit(context.item) }
                                }
                            )
                            .font(NowPlayingDisplay.subtitleFont)
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 0, maxWidth: .infinity)
                            .layoutPriority(1)
                            trailingTimeButton(at: position)
                        }
                        .padding(.horizontal, ScrubberControl.knobSize / 2)
                        .frame(height: Self.subtitleHeight)
                        Scrubber(
                            position: position, duration: playback.duration,
                            downloaded: playback.downloaded, ink: .labelColor, isAccent: false, isLoading: isLoading
                        ) { playback.seek(to: $0) }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(height: Self.scrubberHeight)
                    }
                }
            }
        } accessory: {
            LiveLevelIndicator(isAnimating: playback.isPlaying)
                .frame(width: Self.levelWidth, height: Self.levelHeight)
                .foregroundStyle(levelTint.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.secondary))
                .opacity(isLoading ? 0 : 1)
                .animation(Motion.standard, value: isLoading)
                .accessibilityHidden(true)
        }
    }

    private func elapsedTime(at position: TimeInterval) -> some View {
        Text(Formats.trackTime(seconds: Int(position)))
            .font(NowPlayingDisplay.timeFont)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .frame(minWidth: 0, idealWidth: NowPlayingDisplay.timeWidth, maxWidth: NowPlayingDisplay.timeWidth, alignment: .leading)
            .clipped()
            .opacity(isHovered ? 1 : 0)
            .animation(Motion.quick, value: isHovered)
            .accessibilityHidden(true)
    }

    private func trailingTimeButton(at position: TimeInterval) -> some View {
        let trailing = trailingTime(at: position)
        return Button {
            showsRemaining.toggle()
        } label: {
            Text(trailing)
                .font(NowPlayingDisplay.timeFont)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(minWidth: 0, idealWidth: NowPlayingDisplay.timeWidth, maxWidth: NowPlayingDisplay.timeWidth, alignment: .trailing)
                .clipped()
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .opacity(isHovered ? 1 : 0)
        .allowsHitTesting(isHovered)
        .animation(Motion.quick, value: isHovered)
        .help("Click to switch between remaining time and total duration")
        .accessibilityLabel(timeLabel(trailing))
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

private struct RadioDisplay: View {
    let station: InternetRadioStation
    let radio: RadioPlayer
    let isLoading: Bool

    private static let stopSymbol: CGFloat = 10
    private static let stopSide: CGFloat = 18
    private static let liveHeight: CGFloat = 5

    var body: some View {
        DisplayRow {
            DisplayArtwork(isLoading: isLoading) {
                StationArtworkImage(name: station.name, image: radio.stationImage)
            }
        } center: {
            VStack(spacing: 0) {
                DisplayTitle(station.name) {
                    Text(radio.streamTitle ?? radio.statusText)
                        .contentTransition(.opacity)
                        .animation(Motion.standard, value: radio.streamTitle)
                }
                LiveTrack(status: radio.status, statusText: radio.statusText, isLoading: isLoading)
                    .frame(height: Self.liveHeight)
            }
        } accessory: {
            Button {
                radio.stop()
            } label: {
                Image(systemName: "stop.fill")
                    .font(.system(size: Self.stopSymbol, weight: .semibold))
                    .frame(width: Self.stopSide, height: Self.stopSide)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .allowsWindowActivationEvents(true)
            .help("Stop")
            .accessibilityLabel(Text("Stop"))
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
        HStack(spacing: 0) {
            LiveLevelIndicator(isAnimating: isLive)
                .frame(width: Self.levelWidth, height: Self.levelHeight)
                .foregroundStyle(isLive ? Palette.accent : Color.secondary)
                .frame(width: NowPlayingDisplay.timeWidth, alignment: .leading)
            Capsule()
                .fill(isLive ? Color.primary.opacity(Self.liveFill) : Palette.selectedFill)
                .overlay { if isLoading { LiveSweep() } }
                .clipShape(.capsule)
                .frame(height: ScrubberControl.restingHeight)
                .padding(.horizontal, ScrubberControl.knobSize / 2)
                .frame(height: ScrubberControl.knobSize)
            Text("Live")
                .textCase(.uppercase)
                .tracking(Self.labelTracking)
                .foregroundStyle(isLive ? Palette.accent : Color.secondary)
                .frame(width: NowPlayingDisplay.timeWidth, alignment: .trailing)
        }
        .font(NowPlayingDisplay.timeFont.weight(.semibold))
        .animation(Motion.standard, value: isLive)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(statusText)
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

private struct VolumeSlider: View, Equatable {
    let playback: Playback
    let layout: LiveWidth

    @State private var isHovered = false
    @State private var isDragging = false

    private static let icon: CGFloat = 10
    private static let fillOpacity = 0.85

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.playback === rhs.playback && lhs.layout === rhs.layout
    }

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
                    .fill(Color.primary.opacity(Self.fillOpacity))
                    .frame(width: length * level, height: height)
                Circle()
                    .fill(.white)
                    .overlay { Circle().strokeBorder(.black.opacity(0.14), lineWidth: Stroke.hairline) }
                    .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
                    .frame(width: knob, height: knob)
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
        .frame(width: layout.volumeWidth, height: knob)
        .animation(nil, value: layout.volumeWidth)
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
