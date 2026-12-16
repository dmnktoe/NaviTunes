import LibraryStore
import SwiftData
import SwiftUI

/// Was das Fenster je nach Zustand der App zeigt.
struct RootView: View {
    @Environment(AppModel.self) private var app
    @AppStorage(SettingsKey.syncOnActivate, store: AppProfile.defaults) private var syncOnActivate = true
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Group {
            switch app.stage {
            case .launching:
                Color.clear
            case .needsSetup:
                ServerSetupView()
            case .ready:
                if let session = app.session {
                    MainView(session: session)
                        .modelContainer(session.library.container)
                        // Anderer Server, andere Mediathek: Ansicht samt Abfragen neu aufbauen.
                        .id(session.library.location.serverID)
                }
            }
        }
        .frame(minWidth: 960, minHeight: 480)
        .task {
            let isFirstStart = AppDelegate.model == nil
            AppDelegate.model = app
            await app.start()
            // War der Mini-Player beim Beenden offen, kommt er mit dem Hauptfenster wieder.
            if isFirstStart, AppProfile.defaults.bool(forKey: SettingsKey.miniPlayerOpen) {
                openWindow(id: "mini")
            }
        }
        .background(WindowVisibility { isOpen, _ in WindowState.shared.mainIsOpen = isOpen })
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if syncOnActivate { app.refreshIfStale() }
        }
    }
}

extension FocusedValues {
    /// Setzt den Cursor ins Suchfeld des Fensters.
    @Entry var focusSearch: (() -> Void)?
}

/// „Suchen“ (⌘F) im Menü „Bearbeiten“.
struct SearchCommands: Commands {
    @FocusedValue(\.focusSearch) private var focusSearch

    var body: some Commands {
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Suchen") { focusSearch?() }
                .keyboardShortcut("f")
                .disabled(focusSearch == nil)
        }
    }
}

/// Das Hauptfenster: Seitenleiste links, Inhalt rechts, darüber die Toolbar mit Steuerung und LCD.
struct MainView: View {
    let session: AppModel.Session

    @State private var search = ""
    /// Farben des laufenden Covers für die Titelanzeige.
    @State private var tint = CoverTint()
    @State private var smartLists = SmartLists()
    @State private var detailWidth: CGFloat = 900
    @FocusState private var searchFocused: Bool

    var body: some View {
        NavigationSplitView {
            Sidebar(session: session, smartLists: smartLists)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 320)
        } detail: {
            detail
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { detailWidth = $0 }
                .toolbar { PlayerToolbar(layout: toolbarLayout, session: session, tint: tint) }
                .toolbar(removing: .title)
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Suchen")
        // Das Suchfeld bekommt eine feste Breite; den Rest der Leiste füllt das LCD.
        .background(ToolbarSearchWidth(width: PlayerToolbar.Layout.searchWidth, token: session.playlists.selection))
        .searchFocused($searchFocused)
        .focusedSceneValue(\.focusSearch) { searchFocused = true }
        .navigationTitle("NaviTunes")
        .task(id: session.playback.track?.coverArt) {
            await tint.update(coverID: session.playback.track?.coverArt, covers: session.covers)
        }
        .task(id: session.content.revision) {
            await smartLists.update(from: session.content)
        }
        .animation(.easeInOut(duration: 0.35), value: session.playback.track?.coverArt)
    }

    /// Die Toolbar staucht ihre Elemente nicht selbst, sondern lagert sie aus. Deshalb gibt das Fenster vor,
    /// wie breit das LCD sein darf, und lässt bei wenig Platz den Lautstärkeregler weg.
    private var toolbarLayout: PlayerToolbar.Layout {
        // Immer mit dem Platz für den Ansichtsumschalter der Musikansicht rechnen, damit das LCD
        // beim Wechsel zwischen den Ansichten gleich breit bleibt.
        PlayerToolbar.Layout(available: detailWidth - MusicViewMode.pickerWidth)
    }

    @ViewBuilder
    private var detail: some View {
        switch session.playlists.selection ?? .music {
        case .music:
            MusicView(session: session, search: $search)
        case .artists:
            CategoryView(kind: .artists, session: session, search: $search)
        case .genres:
            CategoryView(kind: .genres, session: session, search: $search)
        case .albums:
            AlbumGridView(
                content: session.content, covers: session.covers, playback: session.playback,
                filter: TrackFilter(search: search)
            ) { selection in
                session.playlists.reveal = selection
                session.playlists.selection = .music
            }
        case .smart(let list):
            SmartListView(list: list, lists: smartLists, session: session, search: search)
                .id(list)
        case .server:
            ServerSummaryView(session: session)
        case .playlist(let id):
            PlaylistView(playlistID: id, session: session, search: search)
                .id(id)
        }
    }
}

/// Steuerung, Lautstärke und LCD: der Kopf des iTunes-Fensters in Liquid Glass.
///
/// Die Elemente zeichnen ihr Glas selbst (statt der gemeinsamen Glasfläche der Toolbar), damit die
/// Steuerknöpfe wie bei iTunes einzeln und rund sind und der Wiedergabeknopf größer ist.
struct PlayerToolbar: ToolbarContent {
    struct Layout: Equatable {
        var lcdWidth: CGFloat
        var showsVolume: Bool

        /// - Parameter available: Breite der Toolbar über dem Inhalt, abzüglich weiterer Elemente der Ansicht.
        /// Feste Breite des Suchfelds rechts.
        static let searchWidth: CGFloat = 200
        /// Steuerknöpfe samt Rand links (142) und Lautstärkeregler (134).
        static let controlsWidth: CGFloat = 142
        static let volumeWidth: CGFloat = 134
        /// Suchfeld und die Abstände zwischen den Elementen rechts vom LCD.
        static let trailingWidth: CGFloat = searchWidth + 50

        init(available: CGFloat) {
            // Das LCD füllt alles zwischen Steuerung und Ansichtsumschalter, wie bei iTunes.
            let withVolume = available - Self.controlsWidth - Self.volumeWidth - Self.trailingWidth
            showsVolume = withVolume >= LCDDisplay.minimumWidth + 120
            lcdWidth = max(LCDDisplay.minimumWidth, showsVolume ? withVolume : withVolume + Self.volumeWidth)
        }
    }

    let layout: Layout
    let session: AppModel.Session
    let tint: CoverTint

    var body: some ToolbarContent {
        // Jedes Bedienelement als eigenes Toolbar-Element: Sonst übernehmen alle für VoiceOver
        // die Bezeichnung des ersten.
        let playback = session.playback
        ToolbarItem(placement: .navigation) {
            RoundGlassButton("Zurück", systemImage: "backward.fill", diameter: 30) { playback.previous() }
                .disabled(playback.track == nil)
                .help("Zum Titelanfang, am Anfang zum vorigen Titel")
                // Bündig mit dem linken Rand der Cover darunter (das Raster hat 24 pt Rand).
                .padding(.leading, 24)
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .navigation) {
            RoundGlassButton(
                playback.isPlaying ? "Pause" : "Wiedergabe",
                systemImage: playback.isPlaying ? "pause.fill" : "play.fill",
                diameter: 40, symbolSize: 18
            ) {
                playback.togglePlayPause()
            }
            .help(playback.isPlaying ? "Pause" : "Wiedergabe")
            .padding(.horizontal, 5)
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .navigation) {
            RoundGlassButton("Weiter", systemImage: "forward.fill", diameter: 30) { playback.next() }
                .disabled(playback.track == nil)
                .help("Nächster Titel")
        }
        .sharedBackgroundVisibility(.hidden)
        if layout.showsVolume {
            ToolbarItem(placement: .navigation) {
                VolumeSlider(playback: playback)
                    .padding(.leading, 8)
            }
            .sharedBackgroundVisibility(.hidden)
        }
        ToolbarItem(placement: .navigation) {
            LCDDisplay(width: layout.lcdWidth, session: session, tint: tint)
                .padding(.horizontal, 8)
        }
        .sharedBackgroundVisibility(.hidden)
    }
}

/// Runder Knopf aus Glas, das auf Zeiger und Klick reagiert; der Wiedergabeknopf ist größer, wie bei iTunes.
private struct RoundGlassButton: View {
    let title: String
    let systemImage: String
    let diameter: CGFloat
    var symbolSize: CGFloat = 12
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled

    init(
        _ title: String, systemImage: String, diameter: CGFloat, symbolSize: CGFloat = 12,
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
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(.system(size: symbolSize, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: diameter, height: diameter)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .foregroundStyle(isEnabled ? .primary : .tertiary)
        .glassEffect(.regular.interactive(isEnabled), in: .circle)
        // Liegt das Fenster im Hintergrund, zählt schon der erste Klick, nicht erst der zweite.
        .allowsWindowActivationEvents(true)
        .accessibilityLabel(Text(title))
    }
}

/// Lautstärke in einer Glaskapsel, mit den Lautsprechern von iTunes links und rechts.
private struct VolumeSlider: View {
    let playback: Playback

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "speaker.fill")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Slider(value: Binding(get: { playback.volume }, set: { playback.setVolume($0) })) {
                Text("Lautstärke")
            }
            .labelsHidden()
            .controlSize(.mini)
            .frame(width: 84)
            Image(systemName: "speaker.wave.3.fill")
                .font(.system(size: 9))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .glassEffect(.regular, in: .capsule)
    }
}

/// Gibt dem Suchfeld der Toolbar eine feste Breite. SwiftUI bietet dafür nichts an; das Feld ist ein
/// `NSSearchToolbarItem`, dessen bevorzugte Breite sich setzen lässt.
private struct ToolbarSearchWidth<Token: Equatable>: NSViewRepresentable {
    let width: CGFloat
    /// Ändert sich die Ansicht, baut SwiftUI die Toolbar neu: dann erneut anwenden.
    let token: Token

    func makeNSView(context: Context) -> Probe { Probe(width: width) }

    func updateNSView(_ probe: Probe, context: Context) {
        probe.width = width
        probe.applySoon()
    }

    final class Probe: NSView {
        var width: CGFloat

        init(width: CGFloat) {
            self.width = width
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("nicht benutzt") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applySoon()
        }

        /// Die Toolbar-Elemente entstehen erst nach dem Aufbau der Ansicht.
        func applySoon() {
            apply()
            DispatchQueue.main.async { [weak self] in self?.apply() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.apply() }
        }

        private func apply() {
            for case let item as NSSearchToolbarItem in window?.toolbar?.items ?? [] {
                if item.preferredWidthForSearchField != width { item.preferredWidthForSearchField = width }
            }
        }
    }
}
