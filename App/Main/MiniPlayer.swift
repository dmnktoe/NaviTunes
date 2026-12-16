import AppKit
import LibraryStore
import NaviTunesUI
import SwiftUI

/// Welche Fenster gerade offen sind, damit das Menü „Fenster“ die passenden Befehle zeigt.
@Observable
final class WindowState {
    static let shared = WindowState()

    var miniPlayerIsOpen = false
    var mainIsOpen = false
    /// Beim Beenden schließt die App ihre Fenster selbst; das zählt nicht als „vom Benutzer geschlossen“.
    @ObservationIgnored var isTerminating = false
    @ObservationIgnored weak var miniWindow: NSWindow?
    /// Öffnet das Hauptfenster von außerhalb der Oberfläche (`AppDelegate`). Das Menü „Fenster“ setzt
    /// den Block, sobald es aufgebaut ist: also schon beim Start, auch ohne ein offenes Fenster.
    @ObservationIgnored var openMainWindow: (() -> Void)?

    /// Schließt den Mini-Player direkt über sein Fenster. `dismissWindow` greift bei ihm nicht,
    /// weil er keine Titelleiste hat.
    func closeMiniPlayer() { miniWindow?.close() }
}

/// Der Mini-Player: ein kleines Fenster mit Cover, Titel, Spulbalken und Steuerung, wie bei iTunes.
/// Es schwebt auf Wunsch über allen anderen Fenstern und lässt sich überall an seiner Fläche ziehen.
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
                Text(track.map(Self.subtitle) ?? (session == nil ? "Nicht angemeldet" : "Keine Wiedergabe"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.top, 1)

                Spacer(minLength: 4)
                progress(playback)
                Spacer(minLength: 6)
                controls(session: session, playback: playback)
            }
            // Die Titelzeile weicht dem Schließknopf nicht aus: Er liegt über dem Cover.
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .frame(width: Self.width, height: Self.height)
        // Das Fenster hat keine sichtbare Titelleiste, rechnet ihre Höhe aber weiter mit ein. Der Inhalt
        // ragt deshalb nach oben in sie hinein, damit das Fenster genau so hoch ist wie der Inhalt.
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
            // Beim Beenden gehen alle Fenster zu; gemerkt wird der Stand davor.
            if !state.isTerminating {
                AppProfile.defaults.set(isOpen, forKey: SettingsKey.miniPlayerOpen)
            }
        })
    }

    private static func subtitle(_ track: TrackRow) -> String {
        [track.artist, track.album].filter { !$0.isEmpty }.joined(separator: " — ")
    }

    /// Glas, leicht in den Farben des laufenden Covers getönt.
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
        .help(track.map { "\($0.album) im Hauptfenster zeigen" } ?? "Hauptfenster zeigen")
        .accessibilityLabel(track.map { "Cover von \($0.album). Im Hauptfenster zeigen" } ?? "Hauptfenster zeigen")
    }

    @ViewBuilder
    private func progress(_ playback: Playback?) -> some View {
        let position = playback?.position ?? 0
        let duration = playback?.duration ?? 0
        HStack(spacing: 6) {
            Text(Formats.trackTime(seconds: Int(position)))
                .frame(minWidth: 28, alignment: .trailing)
                .accessibilityHidden(true)
            Scrubber(position: position, duration: duration, downloaded: playback?.downloaded, ink: .labelColor) {
                playback?.seek(to: $0)
            }
            .disabled(playback?.track == nil)
            // Wie im Hauptfenster: ein Klick wechselt zwischen Restzeit und Gesamtdauer.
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
            .help(showsRemaining ? "Gesamtdauer zeigen" : "Restzeit zeigen")
            .accessibilityLabel(showsRemaining ? "Restzeit" : "Gesamtdauer")
        }
        .font(.system(size: 10).monospacedDigit())
        .foregroundStyle(.secondary)
    }

    private func controls(session: AppModel.Session?, playback: Playback?) -> some View {
        let hasTrack = playback?.track != nil
        return HStack(spacing: 2) {
            MiniButton("Zurück", systemImage: "backward.fill") { playback?.previous() }
                .disabled(!hasTrack)
            MiniButton(
                playback?.isPlaying == true ? "Pause" : "Wiedergabe",
                systemImage: playback?.isPlaying == true ? "pause.fill" : "play.fill",
                diameter: 32, symbolSize: 17
            ) {
                playback?.togglePlayPause()
            }
            .disabled(playback == nil)
            MiniButton("Weiter", systemImage: "forward.fill") { playback?.next() }
                .disabled(!hasTrack)

            Spacer(minLength: 6)

            Image(systemName: "speaker.wave.2.fill")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Slider(value: Binding(get: { playback?.volume ?? 0 }, set: { playback?.setVolume($0) })) {
                Text("Lautstärke")
            }
            .labelsHidden()
            .controlSize(.mini)
            .frame(width: 62)
            .disabled(playback == nil)
            .padding(.trailing, 4)

            MiniButton(
                floats ? "Nicht mehr im Vordergrund halten" : "Immer im Vordergrund halten",
                systemImage: floats ? "pin.fill" : "pin", diameter: 24, symbolSize: 11
            ) {
                floats.toggle()
            }
            MiniButton("Zum Hauptfenster wechseln", systemImage: "macwindow", diameter: 24, symbolSize: 12) {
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

/// Ein Symbolknopf des Mini-Players: ohne Rahmen, unter dem Mauszeiger mit einem runden Schimmer.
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
        // Liegt das Fenster im Hintergrund, zählt schon der erste Klick.
        .allowsWindowActivationEvents(true)
        .help(title)
        .accessibilityLabel(title)
    }
}

/// Richtet das Fenster des Mini-Players ein: Ebene, Ziehen an der Fläche, Schließknopf nur unter dem
/// Mauszeiger, und die gemerkte Position.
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
            // SwiftUI setzt das Fenster beim Öffnen selbst an seinen Standardplatz; danach an den gemerkten.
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

/// Meldet, ob das Fenster, in dem die Ansicht liegt, gerade offen ist.
///
/// `onAppear` und `onDisappear` reichen dafür nicht: Ein geschlossenes Fenster behält seinen Inhalt, und
/// beim nächsten Öffnen meldet sich die Ansicht nicht noch einmal.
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
        /// Ein Fenster verschwindet mit einer kurzen Animation und gilt so lange noch als sichtbar.
        private var closingUntil = Date.distantPast
        private static let closeAnimation: TimeInterval = 0.6

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            // Beim Schließen nimmt SwiftUI zuerst den Inhalt aus dem Fenster: Auch das heißt „zu“.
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
            // `dismissWindow` blendet das Fenster nur aus, ohne es zu schließen: Das zeigt allein `isVisible`.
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

        /// Liest den Stand sofort und noch einmal, wenn eine Animation vorbei ist.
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

/// Die Einträge der App im Menü „Fenster“: Hauptfenster, Mini-Player und der Wechsel zwischen beiden
/// (⇧⌘M wie bei iTunes).
struct MiniPlayerCommands: Commands {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    var body: some Commands {
        CommandGroup(before: .windowList) {
            let state = WindowState.shared
            let _ = (state.openMainWindow = { openWindow(id: "main") })
            // Holt das Hauptfenster zurück, wenn es geschlossen ist, sonst nach vorn.
            Button("NaviTunes") { openWindow(id: "main") }
                .keyboardShortcut("0")

            Button(state.miniPlayerIsOpen ? "Mini-Player ausblenden" : "Mini-Player einblenden") {
                if state.miniPlayerIsOpen {
                    state.closeMiniPlayer()
                } else {
                    openWindow(id: "mini")
                }
            }
            .keyboardShortcut("m", modifiers: [.command, .control])

            // Erst das eine Fenster öffnen, dann das andere schließen: So ist nie keines offen.
            if state.mainIsOpen || !state.miniPlayerIsOpen {
                Button("Zum Mini-Player wechseln") {
                    openWindow(id: "mini")
                    dismissWindow(id: "main")
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
            } else {
                Button("Zum Hauptfenster wechseln") {
                    openWindow(id: "main")
                    state.closeMiniPlayer()
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
            }
        }
    }
}
