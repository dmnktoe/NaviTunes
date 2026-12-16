#if os(macOS)
import LibraryStore
import NaviTunesCore
import SwiftData
import SwiftUI

/// What the window shows, depending on the state of the app.
struct RootView: View {
    @Environment(AppModel.self) private var app
    @AppStorage(SettingsKey.syncOnActivate, store: AppProfile.defaults) private var syncOnActivate = true
    @Environment(\.openWindow) private var openWindow
    @Environment(\.undoManager) private var undoManager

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
                        // Different server, different library: rebuild the view including its queries.
                        .id(session.library.location.serverID)
                }
            }
        }
        .frame(minWidth: 960, minHeight: 480)
        .task {
            let isFirstStart = AppDelegate.model == nil
            AppDelegate.model = app
            await app.start()
            // If the MiniPlayer was open at quit, it comes back with the main window.
            if isFirstStart, AppProfile.defaults.bool(forKey: SettingsKey.miniPlayerOpen) {
                openWindow(id: "mini")
            }
        }
        .background(WindowVisibility { isOpen, _ in WindowState.shared.mainIsOpen = isOpen })
        // Undo steps edit the server they were made on; after switching they would reach the wrong one.
        .onChange(of: app.session?.account) { undoManager?.removeAllActions() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if syncOnActivate { app.refreshIfStale() }
        }
    }
}

extension FocusedValues {
    /// Puts the cursor into the search field of the window.
    @Entry var focusSearch: (() -> Void)?
}

/// “Find” (⌘F) in the Edit menu.
struct SearchCommands: Commands {
    @FocusedValue(\.focusSearch) private var focusSearch

    var body: some Commands {
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("Find") { focusSearch?() }
                .keyboardShortcut("f")
                .disabled(focusSearch == nil)
        }
    }
}

/// The main window: sidebar on the left, content on the right, above them the toolbar with the controls and the LCD.
struct MainView: View {
    let session: AppModel.Session

    @State private var search = ""
    /// Colors of the current cover for the now-playing display.
    @State private var tint = CoverTint()
    @State private var smartLists = SmartLists()
    @State private var detailWidth: CGFloat = 900
    /// Album and artist pages opened on top of the sidebar selection.
    @State private var pages = LibraryPageStack()
    @FocusState private var searchFocused: Bool

    var body: some View {
        NavigationSplitView {
            Sidebar(session: session, smartLists: smartLists)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 320)
        } detail: {
            LibraryPageHost(pages: pages, session: session, search: search) { detail }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { detailWidth = $0 }
                .toolbar { PlayerToolbar(layout: toolbarLayout, session: session, tint: tint) }
                .toolbar(removing: .title)
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Search")
        // The search field gets a fixed width; the LCD fills the rest of the bar.
        .background(ToolbarSearchWidth(width: PlayerToolbar.Layout.searchWidth, token: session.playlists.selection))
        // Opening and closing a page changes the toolbar items too.
        .background(ToolbarSearchWidth(width: PlayerToolbar.Layout.searchWidth, token: pages.current))
        .searchFocused($searchFocused)
        .focusedSceneValue(\.focusSearch) { searchFocused = true }
        .navigationTitle("NaviTunes")
        .task(id: session.playback.track?.coverArt) {
            await tint.update(coverID: session.playback.track?.coverArt, covers: session.covers)
        }
        .task(id: session.content.revision) {
            await smartLists.update(from: session.content)
            await session.smartPlaylists.update()
        }
        .animation(.easeInOut(duration: 0.35), value: session.playback.track?.coverArt)
    }

    /// The toolbar does not shrink its items itself but moves them into the overflow menu. So the window
    /// decides how wide the LCD may be and leaves out the volume slider when space is short.
    private var toolbarLayout: PlayerToolbar.Layout {
        // Always reserve the space for the view switcher of the songs view, so the LCD keeps
        // its width when switching between views.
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
        case .smartPlaylist(let id):
            SmartListView(smartPlaylist: id, session: session, search: search)
                .id(id)
        case .server:
            ServerSummaryView(session: session)
        case .radio:
            RadioView(session: session)
        case .playlist(let id):
            PlaylistView(playlistID: id, session: session, search: search)
                .id(id)
        }
    }
}

/// Controls, volume and LCD: the head of the iTunes window in Liquid Glass.
///
/// The items draw their own glass (instead of the shared glass surface of the toolbar), so that the
/// control buttons are separate and round as in iTunes, and the play button is larger.
struct PlayerToolbar: ToolbarContent {
    struct Layout: Equatable {
        var lcdWidth: CGFloat
        var showsVolume: Bool

        /// - Parameter available: Width of the toolbar above the content, minus other items of the view.
        /// Fixed width of the search field on the right.
        static let searchWidth: CGFloat = 200
        /// Control buttons including the left margin (142) and volume slider (134).
        static let controlsWidth: CGFloat = 142
        static let volumeWidth: CGFloat = 134
        /// Search field and the spacing between the items to the right of the LCD.
        static let trailingWidth: CGFloat = searchWidth + 50

        init(available: CGFloat) {
            // The LCD fills everything between the controls and the view switcher, as in iTunes.
            let withVolume = available - Self.controlsWidth - Self.volumeWidth - Self.trailingWidth
            showsVolume = withVolume >= LCDDisplay.minimumWidth + 120
            lcdWidth = max(LCDDisplay.minimumWidth, showsVolume ? withVolume : withVolume + Self.volumeWidth)
        }
    }

    let layout: Layout
    let session: AppModel.Session
    let tint: CoverTint

    var body: some ToolbarContent {
        // Each control as its own toolbar item: otherwise they all take the label of the first
        // one for VoiceOver.
        let playback = session.playback
        ToolbarItem(placement: .navigation) {
            RoundGlassButton(String(localized: "Previous"), systemImage: "backward.fill", diameter: 30) { playback.previous() }
                .disabled(playback.track == nil)
                .help("Go to the beginning of the song; at the beginning, go to the previous song")
                // Aligned with the left edge of the covers below (the grid has a 24 pt margin).
                .padding(.leading, 24)
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .navigation) {
            RoundGlassButton(
                playback.isPlaying ? String(localized: "Pause") : String(localized: "Play"),
                systemImage: playback.isPlaying ? "pause.fill" : "play.fill",
                diameter: 40, symbolSize: 18
            ) {
                playback.togglePlayPause()
            }
            .help(playback.isPlaying ? String(localized: "Pause") : String(localized: "Play"))
            .padding(.horizontal, 5)
        }
        .sharedBackgroundVisibility(.hidden)
        ToolbarItem(placement: .navigation) {
            RoundGlassButton(String(localized: "Next"), systemImage: "forward.fill", diameter: 30) { playback.next() }
                .disabled(playback.track == nil)
                .help("Next")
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

/// Round glass button that responds to pointer and click; the play button is larger, as in iTunes.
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
        // When the window is in the background, the first click already counts, not only the second.
        .allowsWindowActivationEvents(true)
        .accessibilityLabel(Text(title))
    }
}

/// Volume in a glass capsule, with the iTunes speakers on the left and right.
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
        .padding(.horizontal, 10)
        .frame(height: 30)
        .glassEffect(.regular, in: .capsule)
    }
}

/// Gives the toolbar search field a fixed width. SwiftUI offers nothing for this; the field is an
/// `NSSearchToolbarItem`, whose preferred width can be set.
private struct ToolbarSearchWidth<Token: Equatable>: NSViewRepresentable {
    let width: CGFloat
    /// When the view changes, SwiftUI rebuilds the toolbar: apply again then.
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

        required init?(coder: NSCoder) { fatalError("not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applySoon()
        }

        /// The toolbar items only exist after the view has been built.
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
#endif
