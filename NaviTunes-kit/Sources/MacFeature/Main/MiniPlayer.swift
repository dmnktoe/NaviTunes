#if os(macOS)
import AppKit
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI

/// Which windows are currently open, so the Window menu shows the right commands.
@Observable
final class WindowState {
    static let shared = WindowState()

    var miniPlayerIsOpen = false
    var mainIsOpen = false
    /// When quitting, the app closes its windows itself; that does not count as “closed by the user”.
    @ObservationIgnored var isTerminating = false
    @ObservationIgnored weak var miniWindow: NSWindow?
    /// Opens the main window from outside the user interface (`AppDelegate`). The Window menu sets
    /// the closure as soon as it is built: that is, already at launch, even without an open window.
    @ObservationIgnored var openMainWindow: (() -> Void)?

    /// Closes the MiniPlayer directly through its window. `dismissWindow` does not work for it
    /// because it has no title bar.
    func closeMiniPlayer() { miniWindow?.close() }
}

/// The MiniPlayer: a small window with cover, title, scrubber and controls, as in iTunes.
/// If desired, it floats above all other windows, and it can be dragged anywhere on its surface.
struct MiniPlayerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openWindow) private var openWindow

    @AppStorage(SettingsKey.miniPlayerFloats, store: AppProfile.defaults) private var floats = true
    @AppStorage(SettingsKey.lcdShowsRemaining, store: AppProfile.defaults) private var showsRemaining = true
    @State private var tint = CoverTint()
    @State private var isHovered = false
    @State private var titleBarHeight: CGFloat = 32

    static let width: CGFloat = 388
    static let height: CGFloat = 116
    private static let cover: CGFloat = 92

    var body: some View {
        let session = app.session
        let playback = session?.playback
        let track = playback?.track

        HStack(spacing: 12) {
            cover(session: session, track: track)

            VStack(alignment: .leading, spacing: 0) {
                Text(track?.title ?? "NaviTunes")
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(track.map(Self.subtitle) ?? (session == nil ? String(localized: "Not Signed In") : String(localized: "Not Playing")))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.top, 1)

                Spacer(minLength: 4)
                progress(playback)
                Spacer(minLength: 6)
                controls(session: session, playback: playback)
            }
            // The title line does not make room for the close button: it lies over the cover.
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .frame(width: Self.width, height: Self.height)
        // The window has no visible title bar but still counts its height. So the content reaches
        // up into it, making the window exactly as tall as the content.
        .frame(width: Self.width, height: max(Self.height - titleBarHeight, 1), alignment: .bottom)
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { titleBarHeight = $0 }
        .background { backdrop.ignoresSafeArea() }
        .onHover { isHovered = $0 }
        .background(MiniWindowSetup(floats: floats, showsClose: isHovered))
        .task(id: track?.coverArt) {
            guard let session else { return }
            await tint.update(coverID: track?.coverArt, covers: session.covers)
        }
        .animation(.smooth(duration: 0.6), value: tint.palette)
        .background(WindowVisibility { isOpen, window in
            let state = WindowState.shared
            state.miniWindow = window
            state.miniPlayerIsOpen = isOpen
            // When quitting, all windows close; the state from before is what gets remembered.
            if !state.isTerminating {
                AppProfile.defaults.set(isOpen, forKey: SettingsKey.miniPlayerOpen)
            }
        })
    }

    private static func subtitle(_ track: TrackRow) -> String {
        [track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " — ")
    }

    /// Glass, lightly tinted in the colors of the current cover.
    private var backdrop: some View {
        ZStack {
            Rectangle().fill(.regularMaterial)
            LinearGradient(
                colors: [
                    tint.palette.accent.opacity(tint.palette.isColorful ? 0.26 : 0),
                    tint.palette.base.opacity(tint.palette.isColorful ? 0.1 : 0),
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        }
    }

    private func cover(session: AppModel.Session?, track: TrackRow?) -> some View {
        Button {
            showInMainWindow(session: session, track: track)
        } label: {
            Group {
                if let session {
                    NowPlayingCover(id: track?.coverArt, covers: session.covers)
                } else {
                    Rectangle().fill(.quaternary)
                }
            }
            .frame(width: Self.cover, height: Self.cover)
            .saturation(session?.playback.isPlaying == false && track != nil ? 0.55 : 1)
            .clipShape(.rect(cornerRadius: 10))
            .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.white.opacity(0.14), lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.22), radius: 8, y: 3)
            .animation(.smooth(duration: 0.6), value: session?.playback.isPlaying)
        }
        .buttonStyle(.plain)
        .help(track.map { String(localized: "Show \($0.album) in the main window") } ?? String(localized: "Show main window"))
        .accessibilityLabel(
            track.map { String(localized: "Artwork of \($0.album). Show in the main window") } ?? String(localized: "Show main window")
        )
    }

    /// Follows the running position four times a second while playing.
    private func progress(_ playback: Playback?) -> some View {
        TimelineView(.animation(minimumInterval: 0.25, paused: playback?.isPositionRunning != true)) { context in
            progress(playback, at: playback?.position(at: context.date) ?? 0)
        }
    }

    @ViewBuilder
    private func progress(_ playback: Playback?, at position: TimeInterval) -> some View {
        let duration = playback?.duration ?? 0
        HStack(spacing: 6) {
            Text(Formats.trackTime(seconds: Int(position)))
                .frame(minWidth: 28, alignment: .trailing)
                .accessibilityHidden(true)
            Scrubber(position: position, duration: duration, downloaded: playback?.downloaded, ink: .labelColor) {
                playback?.seek(to: $0)
            }
            .disabled(playback?.track == nil)
            // As in the main window: a click switches between remaining time and total duration.
            Button {
                showsRemaining.toggle()
            } label: {
                Text(showsRemaining
                    ? "-" + Formats.trackTime(seconds: Int(max(duration - position, 0)))
                    : Formats.trackTime(seconds: Int(duration)))
                    .frame(minWidth: 32, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(showsRemaining ? String(localized: "Show total duration") : String(localized: "Show remaining time"))
            .accessibilityLabel(showsRemaining ? String(localized: "Remaining time") : String(localized: "Total duration"))
        }
        .font(.system(size: 10).monospacedDigit())
        .foregroundStyle(.secondary)
    }

    private func controls(session: AppModel.Session?, playback: Playback?) -> some View {
        let hasTrack = playback?.track != nil
        return HStack(spacing: 2) {
            MiniButton(String(localized: "Previous"), systemImage: "backward.fill") { playback?.previous() }
                .disabled(!hasTrack)
            MiniButton(
                playback?.isPlaying == true ? String(localized: "Pause") : String(localized: "Play"),
                systemImage: playback?.isPlaying == true ? "pause.fill" : "play.fill",
                diameter: 32, symbolSize: 17
            ) {
                playback?.togglePlayPause()
            }
            .disabled(playback == nil)
            MiniButton(String(localized: "Next"), systemImage: "forward.fill") { playback?.next() }
                .disabled(!hasTrack)

            Spacer(minLength: 6)

            Image(systemName: "speaker.wave.2.fill")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Slider(value: Binding(get: { playback?.volume ?? 0 }, set: { playback?.setVolume($0) })) {
                Text("Volume")
            }
            .labelsHidden()
            .controlSize(.mini)
            .frame(width: 62)
            .disabled(playback == nil)
            .padding(.trailing, 4)

            MiniButton(
                floats ? String(localized: "Don’t Keep on Top") : String(localized: "Keep on Top"),
                systemImage: floats ? "pin.fill" : "pin", diameter: 24, symbolSize: 11
            ) {
                floats.toggle()
            }
            MiniButton(String(localized: "Switch to Main Window"), systemImage: "macwindow", diameter: 24, symbolSize: 12) {
                openWindow(id: "main")
                WindowState.shared.closeMiniPlayer()
            }
        }
    }

    private func showInMainWindow(session: AppModel.Session?, track: TrackRow?) {
        if let session, let track {
            session.playlists.reveal = BrowserSelection(albumID: track.albumID)
            session.playlists.selection = .music
        }
        openWindow(id: "main")
    }
}

/// A symbol button of the MiniPlayer: borderless, with a round highlight under the pointer.
private struct MiniButton: View {
    let title: String
    let systemImage: String
    var diameter: CGFloat = 28
    var symbolSize: CGFloat = 12
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    init(
        _ title: String, systemImage: String, diameter: CGFloat = 28, symbolSize: CGFloat = 12,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.diameter = diameter
        self.symbolSize = symbolSize
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: symbolSize, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: diameter, height: diameter)
                .background(.primary.opacity(isHovered && isEnabled ? 0.1 : 0), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .foregroundStyle(isEnabled ? .primary : .tertiary)
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.15), value: isHovered)
        // When the window is in the background, the first click already counts.
        .allowsWindowActivationEvents(true)
        .help(title)
        .accessibilityLabel(title)
    }
}

/// Sets up the MiniPlayer window: level, dragging by the background, close button only under the
/// pointer, and the remembered position.
private struct MiniWindowSetup: NSViewRepresentable {
    let floats: Bool
    let showsClose: Bool

    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ probe: Probe, context: Context) {
        probe.floats = floats
        probe.showsClose = showsClose
        probe.apply()
    }

    final class Probe: NSView {
        var floats = true
        var showsClose = false
        private var didRestore = false

        private static let autosaveName = "MiniPlayer" + (AppProfile.name.map { "." + $0 } ?? "")

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
            // SwiftUI puts the window at its default position when opening; after that, move it to the remembered one.
            DispatchQueue.main.async { [weak self] in self?.restorePosition() }
        }

        func apply() {
            guard let window else { return }
            window.level = floats ? .floating : .normal
            window.isMovableByWindowBackground = true
            window.collectionBehavior.insert(.fullScreenAuxiliary)
            window.standardWindowButton(.miniaturizeButton)?.isHidden = true
            window.standardWindowButton(.zoomButton)?.isHidden = true
            window.standardWindowButton(.closeButton)?.animator().alphaValue = showsClose ? 1 : 0
        }

        private func restorePosition() {
            guard !didRestore, let window else { return }
            didRestore = true
            window.setFrameUsingName(Self.autosaveName)
            window.setFrameAutosaveName(Self.autosaveName)
        }
    }
}

/// Reports whether the window containing the view is currently open.
///
/// `onAppear` and `onDisappear` are not enough for this: a closed window keeps its content, and
/// the view does not report again the next time the window opens.
struct WindowVisibility: NSViewRepresentable {
    let onChange: (Bool, NSWindow) -> Void

    func makeNSView(context: Context) -> Probe { Probe() }

    func updateNSView(_ probe: Probe, context: Context) { probe.onChange = onChange }

    static func dismantleNSView(_ probe: Probe, coordinator: ()) { probe.stop() }

    final class Probe: NSView {
        var onChange: ((Bool, NSWindow) -> Void)?
        private var observers: [NSObjectProtocol] = []
        private var visibility: NSKeyValueObservation?
        private var lastReported: Bool?
        private weak var lastWindow: NSWindow?
        /// A window disappears with a short animation and counts as visible until it ends.
        private var closingUntil = Date.distantPast
        private static let closeAnimation: TimeInterval = 0.6

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            // When closing, SwiftUI first removes the content from the window: that also means “closed”.
            guard let window else { return report(false) }
            lastWindow = window
            let center = NotificationCenter.default
            observers.append(center.addObserver(
                forName: NSWindow.willCloseNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.windowWillClose() }
            })
            for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didBecomeKeyNotification] {
                observers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.windowChanged() }
                })
            }
            // `dismissWindow` only hides the window without closing it: only `isVisible` shows that.
            visibility = window.observe(\.isVisible) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.windowChanged() }
            }
            DispatchQueue.main.async { [weak self] in self?.windowChanged() }
        }

        func stop() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            visibility = nil
        }

        private func windowWillClose() {
            closingUntil = Date().addingTimeInterval(Self.closeAnimation)
            report(false)
            readLater()
        }

        /// Reads the state immediately and again when an animation is over.
        private func windowChanged() {
            readState()
            readLater()
        }

        private func readLater() {
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.closeAnimation + 0.1) { [weak self] in
                self?.readState()
            }
        }

        private func readState() {
            guard let window, Date() >= closingUntil else { return }
            report(window.isVisible || window.isMiniaturized)
        }

        private func report(_ isOpen: Bool) {
            guard let lastWindow, isOpen != lastReported else { return }
            lastReported = isOpen
            onChange?(isOpen, lastWindow)
        }
    }
}

/// The app's items in the Window menu: main window, MiniPlayer and switching between them
/// (⇧⌘M as in iTunes).
struct MiniPlayerCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some Commands {
        CommandGroup(before: .windowList) {
            let state = WindowState.shared
            let _ = (state.openMainWindow = { openWindow(id: "main") })
            // Brings the main window back if it is closed, otherwise to the front.
            Button("NaviTunes") { openWindow(id: "main") }
                .keyboardShortcut("0")

            Button(state.miniPlayerIsOpen ? String(localized: "Hide MiniPlayer") : String(localized: "Show MiniPlayer")) {
                if state.miniPlayerIsOpen {
                    state.closeMiniPlayer()
                } else {
                    openWindow(id: "mini")
                }
            }
            .keyboardShortcut("m", modifiers: [.command, .control])

            // Open one window first, then close the other: that way there is always one open.
            if state.mainIsOpen || !state.miniPlayerIsOpen {
                Button("Switch to MiniPlayer") {
                    openWindow(id: "mini")
                    dismissWindow(id: "main")
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
            } else {
                Button("Switch to Main Window") {
                    openWindow(id: "main")
                    state.closeMiniPlayer()
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
            }
        }
    }
}
#endif
