#if os(macOS)
import LibraryStore
import yl33lyMusicCore
import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @AppStorage(SettingsKey.syncOnActivate) private var syncOnActivate = true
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
                        .id(session.library.location.serverID)
                }
            }
        }
        .frame(minWidth: 960, minHeight: 480)
        .task {
            let isFirstStart = AppDelegate.model == nil
            AppDelegate.model = app
            await app.start()
            if isFirstStart, AppProfile.defaults.bool(forKey: SettingsKey.miniPlayerOpen) {
                openWindow(id: "mini")
            }
        }
        .background(WindowVisibility { isOpen, _ in WindowState.shared.mainIsOpen = isOpen })
        .onChange(of: app.session?.account) { undoManager?.removeAllActions() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if syncOnActivate { app.refreshIfStale() }
        }
    }
}

extension FocusedValues {
    @Entry var focusSearch: (() -> Void)?
}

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

struct MainView: View {
    let session: AppModel.Session

    @State private var search = ""
    @State private var tint = CoverTint()
    @State private var smartLists = SmartLists()
    @State private var windowWidth: CGFloat = 1200
    @State private var detailWidth: CGFloat = 900
    @State private var layoutWidth: CGFloat = 900
    @State private var sidebarShare: CGFloat = 280
    @State private var sidebarInLayout = true
    @State private var isTogglingSidebar = false
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var pages = LibraryPageStack()
    @FocusState private var searchFocused: Bool

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            Sidebar(session: session, smartLists: smartLists)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 320)
        } detail: {
            LibraryPageHost(pages: pages, session: session, search: search) { detail }
                .onGeometryChange(for: CGFloat.self) { PlayerToolbar.Layout.step($0.size.width) } action: { width in
                    detailWidth = width
                    guard !isTogglingSidebar else { return }
                    withoutAnimation { layoutWidth = width }
                    if columns != .detailOnly {
                        sidebarShare = windowWidth - width
                    }
                }
                .toolbar {
                    PlayerToolbar(layout: toolbarLayout, session: session, tint: tint)
                    ToolbarItem(placement: .primaryAction) {
                        ToolbarViewModeSwitch(playlists: session.playlists)
                    }
                }
                .toolbar(removing: .title)
        }
        .searchable(text: $search, placement: .sidebar, prompt: "Search")
        .searchFocused($searchFocused)
        .focusedSceneValue(\.focusSearch) { searchFocused = true }
        .navigationTitle("yl33ly Music")
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width in
            windowWidth = width
        }
        .task(id: columns) {
            let showsSidebar = columns != .detailOnly
            isTogglingSidebar = true
            if showsSidebar {
                withoutAnimation {
                    sidebarInLayout = true
                    layoutWidth = min(layoutWidth, PlayerToolbar.Layout.step(windowWidth - sidebarShare))
                }
            }
            try? await Task.sleep(for: PlayerToolbar.Layout.sidebarSettle)
            guard !Task.isCancelled else { return }
            withoutAnimation {
                sidebarInLayout = showsSidebar
                layoutWidth = detailWidth
            }
            if showsSidebar {
                sidebarShare = windowWidth - detailWidth
            }
            isTogglingSidebar = false
        }
        .task(id: session.playback.track?.coverArt) {
            await tint.update(coverID: session.playback.track?.coverArt, covers: session.covers)
        }
        .task(id: session.content.revision) {
            await smartLists.update(from: session.content)
            await session.smartPlaylists.update()
        }
    }

    private var toolbarLayout: PlayerToolbar.Layout {
        PlayerToolbar.Layout(
            available: layoutWidth - MusicViewMode.pickerWidth,
            sidebarHidden: !sidebarInLayout
        )
    }

    private func withoutAnimation(_ change: () -> Void) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction, change)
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

private struct ToolbarViewModeSwitch: View {
    let playlists: PlaylistsModel

    @AppStorage(SettingsKey.musicViewMode) private var mode = MusicViewMode.grid

    var body: some View {
        ViewModeSwitch(mode: $mode)
            .disabled((playlists.selection ?? .music) != .music)
    }
}

struct PlayerToolbar: ToolbarContent {
    struct Layout: Equatable {
        var lcdWidth: CGFloat
        var showsVolume: Bool

        static let controlsWidth: CGFloat = 142
        static let volumeWidth: CGFloat = 134
        static let trailingWidth: CGFloat = 50
        static let hiddenSidebarChrome: CGFloat = 230
        static let widthStep: CGFloat = 16
        static let sidebarSettle = Duration.milliseconds(450)

        static func step(_ width: CGFloat) -> CGFloat {
            (width / widthStep).rounded(.down) * widthStep
        }


        init(available: CGFloat, sidebarHidden: Bool) {
            let chrome = sidebarHidden ? Self.hiddenSidebarChrome : 0
            let withVolume = available - chrome - Self.controlsWidth - Self.volumeWidth - Self.trailingWidth
            showsVolume = withVolume >= LCDDisplay.minimumWidth + 120
            lcdWidth = max(LCDDisplay.minimumWidth, showsVolume ? withVolume : withVolume + Self.volumeWidth)
        }
    }

    let layout: Layout
    let session: AppModel.Session
    let tint: CoverTint

    var body: some ToolbarContent {
        let playback = session.playback
        ToolbarItem(placement: .navigation) {
            RoundGlassButton(String(localized: "Previous"), systemImage: "backward.fill", diameter: 30) { playback.previous() }
                .disabled(playback.track == nil)
                .help("Go to the beginning of the song; at the beginning, go to the previous song")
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
        ToolbarItem(placement: .navigation) {
            HStack(spacing: 0) {
                if layout.showsVolume {
                    VolumeSlider(playback: playback)
                        .padding(.leading, 8)
                }
                LCDDisplay(width: layout.lcdWidth, session: session, tint: tint)
                    .padding(.horizontal, 8)
            }
        }
        .sharedBackgroundVisibility(.hidden)
    }
}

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
        .allowsWindowActivationEvents(true)
        .accessibilityLabel(Text(title))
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
        .padding(.horizontal, 10)
        .frame(height: 30)
        .glassEffect(.regular, in: .capsule)
    }
}

#endif

