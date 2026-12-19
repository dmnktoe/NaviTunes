#if os(macOS)
import AudioEngine
import DesignSystem
import SwiftUI
import Tokens
import yl33lyMusicCore

struct MainWindowToolbar: ToolbarContent {
    let session: AppModel.Session
    let smartLists: SmartLists
    let pages: LibraryPageStack
    let layout: MainWindowLayout
    let isSearching: Bool

    @Environment(\.openWindow) private var openWindow

    var body: some ToolbarContent {
        ToolbarItem(id: "main-navigation", placement: .navigation) {
            PlaybackNavigation(
                pages: pages, session: session, layout: layout, isSearching: isSearching,
                transport: TransportControls(session: session)
            )
            .padding(.leading, PlayerToolbarMetrics.leadingInset)
        }
        .sharedBackgroundVisibility(.hidden)
        .visibilityPriority(.high)
        ToolbarItem(id: "main-playback", placement: .primaryAction) {
            PlayerControls(session: session, smartLists: smartLists, pages: pages, layout: layout)
        }
        .sharedBackgroundVisibility(.hidden)
        .visibilityPriority(.high)
        ToolbarSpacer(.flexible, placement: .primaryAction)
        ToolbarItem(id: "main-view-actions", placement: .primaryAction) {
            HStack(spacing: 0) {
                LyricsToolbarButton(playback: session.playback) { openWindow(id: "lyrics") }
                Rectangle()
                    .fill(.quaternary)
                    .frame(width: Stroke.hairline, height: 16)
                    .frame(width: PlayerToolbarMetrics.separatorWidth)
                    .accessibilityHidden(true)
                ToolbarViewModeSwitch(selection: pages.root ?? session.playlists.selection ?? .music, layout: layout)
            }
            .padding(.horizontal, PlayerToolbarMetrics.groupInset)
            .glassEffect(.regular, in: .capsule)
        }
        .sharedBackgroundVisibility(.hidden)
        .visibilityPriority(.high)
    }
}

private struct LyricsToolbarButton: View {
    let playback: Playback
    let open: () -> Void

    var body: some View {
        Button("Show Lyrics", systemImage: "quote.bubble", action: open)
            .buttonStyle(PlayerToolbarButtonStyle())
            .help("Show Lyrics")
            .disabled(playback.track == nil)
    }
}

private struct PlayerControls: View {
    let session: AppModel.Session
    let smartLists: SmartLists
    let pages: LibraryPageStack
    let layout: MainWindowLayout

    var body: some View {
        let metrics = layout.playerMetrics
        HStack(spacing: PlayerToolbarMetrics.groupSpacing) {
            GeometryReader { proxy in
                NowPlayingDisplay(
                    session: session, smartLists: smartLists, pages: pages, displayWidth: proxy.size.width,
                    isResizing: layout.isLiveResizing
                )
            }
            .frame(minWidth: 112, idealWidth: metrics.displayWidth, maxWidth: metrics.displayWidth)
            .frame(height: NowPlayingDisplay.height)
            .layoutPriority(1)
            PlaybackOptions(session: session, volumeWidth: metrics.volumeWidth)
        }
        .animation(nil, value: metrics)
    }
}

private struct TransportControls: View {
    let session: AppModel.Session

    private var playback: Playback { session.playback }
    private var radio: RadioPlayer { session.radio }

    var body: some View {
        HStack(spacing: 0) {
            previousButton
            playButton
            nextButton
        }
        .buttonStyle(PlayerToolbarButtonStyle())
        .padding(.horizontal, PlayerToolbarMetrics.groupInset)
        .glassEffect(.regular, in: .capsule)
    }

    private var isRadio: Bool { radio.station != nil }

    private var previousButton: some View {
        Button {
            if isRadio { radio.playAdjacentStation(by: -1) } else { playback.previousTrackOrRestart() }
        } label: {
            Label(isRadio ? String(localized: "Previous Station") : String(localized: "Previous"), systemImage: "backward.fill")
        }
        .disabled(isRadio ? !radio.canSwitchStations : playback.track == nil)
        .help(
            isRadio ? String(localized: "Previous Station") : String(localized: "Previous")
        )
    }

    private var playButton: some View {
        let isPlaying = isRadio ? radio.isPlaying : playback.isPlaying
        let title = isPlaying ? String(localized: "Pause") : String(localized: "Play")
        return Button {
            session.togglePlayback()
        } label: {
            PlayPauseIcon(isPlaying: isPlaying)
                .accessibilityLabel(title)
        }
        .help(title)
    }

    private var nextButton: some View {
        Button {
            if isRadio { radio.playAdjacentStation(by: 1) } else { playback.next() }
        } label: {
            Label(isRadio ? String(localized: "Next Station") : String(localized: "Next"), systemImage: "forward.fill")
        }
        .disabled(isRadio ? !radio.canSwitchStations : playback.track == nil)
        .help(isRadio ? String(localized: "Next Station") : String(localized: "Next"))
    }
}

private struct PlaybackOptions: View {
    let session: AppModel.Session
    let volumeWidth: CGFloat

    @State private var showsQueue = false

    var body: some View {
        HStack(spacing: 0) {
            VolumeSlider(playback: session.playback, width: volumeWidth)
                .padding(.horizontal, PlayerToolbarMetrics.volumeInset)
            Rectangle()
                .fill(.quaternary)
                .frame(width: Stroke.hairline, height: 16)
                .frame(width: PlayerToolbarMetrics.separatorWidth)
                .accessibilityHidden(true)
            shuffleToggle
            repeatToggle
            queueButton
        }
        .buttonStyle(PlayerToolbarButtonStyle())
        .padding(.horizontal, PlayerToolbarMetrics.groupInset)
        .glassEffect(.regular, in: .capsule)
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
        .disabled(session.radio.station != nil)
        .accessibilityAddTraits(isOn ? [.isToggle, .isSelected] : .isToggle)
    }

    private static func repeatLabel(_ mode: Playback.Queue.RepeatMode) -> String {
        switch mode {
        case .off: String(localized: "Repeat: Off")
        case .all: String(localized: "Repeat: All")
        case .one: String(localized: "Repeat: One")
        }
    }
}

private struct PlayerToolbarButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: 16, weight: .semibold))
            .frame(width: PlayerToolbarMetrics.buttonWidth, height: NowPlayingDisplay.height)
            .background {
                Capsule().fill(.primary.opacity(configuration.isPressed ? 0.13 : 0))
            }
            .modifier(ToolbarHover())
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(.rect)
    }
}

private struct VolumeSlider: View {
    let playback: Playback
    let width: CGFloat

    @State private var isHovered = false
    @State private var isDragging = false

    private static let fillOpacity = 0.85

    var body: some View {
        HStack(spacing: Spacing.s) {
            Image(systemName: speakerSymbol)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .frame(width: PlayerToolbarMetrics.speakerWidth)
                .accessibilityHidden(true)
            track
        }
    }

    private var speakerSymbol: String {
        switch playback.volume {
        case ...0: "speaker.slash"
        case ..<0.33: "speaker.wave.1"
        case ..<0.66: "speaker.wave.2"
        default: "speaker.wave.3"
        }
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
        .frame(minWidth: 28, idealWidth: width, maxWidth: width, minHeight: knob, maxHeight: knob)
        .onHover { isHovered = $0 }
        .animation(Motion.quick, value: isActive)
        .accessibilityRepresentation {
            Slider(value: Binding(get: { playback.volume }, set: { playback.setVolume($0) })) {
                Text("Volume")
            }
        }
    }
}

struct ToolbarHover: ViewModifier {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background {
                Capsule().fill(.primary.opacity(isEnabled && isHovered ? 0.08 : 0))
            }
            .onHover { isHovered = $0 }
    }
}

extension Playback {
    func previousTrackOrRestart() {
        if previousEntry != nil { skipBack() } else { seek(to: 0) }
    }
}

#endif
