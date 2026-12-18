#if os(macOS)
import AudioEngine
import LibraryStore
import yl33lyMusicCore
import SwiftData
import SwiftUI
import Tokens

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
            SystemNotices.shared.install(on: app)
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

    @Environment(AppModel.self) private var app

    @State private var search = ""
    @State private var searchScope = SearchScope.all
    @State private var smartLists = SmartLists()
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var pages = LibraryPageStack()
    @State private var hasStatusBar = false
    @State private var statusBarHeight: CGFloat = 0
    @FocusState private var searchFocused: Bool

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            Sidebar(session: session, smartLists: smartLists)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 320)
        } detail: {
            LibraryPageHost(pages: pages, session: session, search: search) { detail }
                .environment(\.playerBarClearance, playerBarClearance)
                .environment(\.besideStatusBarInset, playerBarClearance + statusBarHeight)
                .onPreferenceChange(StatusBarPresenceKey.self) { hasStatusBar = $0 }
                .onPreferenceChange(StatusBarHeightKey.self) { statusBarHeight = $0 }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    Color.clear
                        .frame(height: hasStatusBar ? 0 : playerBarClearance)
                        .allowsHitTesting(false)
                }
                .overlayPreferenceValue(StatusBarAnchorKey.self) { anchor in
                    GeometryReader { proxy in
                        let statusBar = anchor.map { proxy[$0] }
                        let below = statusBar.map { proxy.size.height - $0.minY } ?? 0
                        ZStack(alignment: .bottomLeading) {
                            if let statusBar, statusBar.minX > 0, PlayerBar.isShown(session: session, app: app) {
                                Rectangle()
                                    .fill(.bar)
                                    .frame(width: statusBar.minX, height: below)
                                    .overlay(alignment: .top) { Divider() }
                            }
                            PlayerBar(session: session, pages: pages)
                                .padding(.bottom, below)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    }
                    .ignoresSafeArea(.container, edges: .bottom)
                }
                .toolbar {
                    ToolbarItem(placement: .navigation) {
                        HistoryButtons(pages: pages, session: session, root: historyRoot)
                    }
                    ToolbarSpacer(.flexible, placement: .primaryAction)
                    PlaybackModeToolbar(session: session)
                    ToolbarSpacer(.fixed, placement: .primaryAction)
                    ToolbarItem(placement: .primaryAction) {
                        ToolbarViewModeSwitch(playlists: session.playlists)
                    }
                }
                .toolbar(removing: .title)
                .environment(\.openLibraryPage, pages.openAction)
                .overlay(alignment: .top) { NoticeBanner(center: app.notices) }
        }
        .searchable(text: $search, placement: .sidebar, prompt: "Search")
        .searchFocused($searchFocused)
        .focusedSceneValue(\.focusSearch) { searchFocused = true }
        .navigationTitle("yl33ly Music")
        .onChange(of: session.playlists.selection) { leaveSearch() }
        .onChange(of: search.isEmpty) { _, isEmpty in
            if isEmpty { searchScope = .all }
        }
        .onChange(of: WindowState.shared.requestedPage, initial: true) { _, page in
            guard let page else { return }
            WindowState.shared.requestedPage = nil
            pages.open(page)
        }
        .task(id: session.content.revision) {
            await smartLists.update(from: session.content)
            await session.smartPlaylists.update()
        }
        .onChange(of: app.notices.pendingAction, initial: true) { _, action in
            guard action == .signIn else { return }
            app.notices.pendingAction = nil
            leaveSearch()
            session.playlists.selection = .server
        }
    }

    private var isSearchShown: Bool {
        !search.trimmingCharacters(in: .whitespaces).isEmpty
    }

    private func leaveSearch() {
        search = ""
    }

    private var playerBarClearance: CGFloat {
        PlayerBar.isShown(session: session, app: app) ? PlayerBar.height : 0
    }

    private var historyRoot: HistoryEntry {
        isSearchShown ? .search : (session.playlists.selection ?? .music).historyEntry(in: session)
    }

    @ViewBuilder
    private var detail: some View {
        if isSearchShown {
            SearchView(query: search, scope: $searchScope, session: session, pages: pages, leave: leaveSearch)
        } else {
            library
        }
    }

    @ViewBuilder
    private var library: some View {
        switch session.playlists.selection ?? .music {
        case .home:
            HomeView(session: session, smartLists: smartLists, pages: pages)
        case .music:
            MusicView(session: session)
        case .artists:
            CategoryView(kind: .artists, session: session)
        case .genres:
            CategoryView(kind: .genres, session: session)
        case .albums:
            AlbumGridView(
                content: session.content, covers: session.covers, playback: session.playback, filter: TrackFilter()
            ) { selection in
                session.playlists.reveal = selection
                session.playlists.selection = .music
            }
        case .smart(.favorites):
            FavoritesView(session: session, pages: pages)
        case .smart(.mostPlayed):
            TopSongsView(session: session, smartLists: smartLists, pages: pages)
        case .smart(let list):
            SmartListView(list: list, lists: smartLists, session: session)
                .id(list)
        case .smartPlaylist(let id):
            SmartListView(smartPlaylist: id, session: session)
                .id(id)
        case .playlists:
            PlaylistsOverview(session: session, smartLists: smartLists)
        case .server:
            ServerSummaryView(session: session)
        case .radio:
            RadioView(session: session)
        case .playlist(let id):
            PlaylistView(playlistID: id, session: session)
                .id(id)
        }
    }
}

private struct PlaybackModeToolbar: ToolbarContent {
    let session: AppModel.Session

    @State private var showsQueue = false

    var body: some ToolbarContent {
        let playback = session.playback
        ToolbarItemGroup(placement: .primaryAction) {
            Toggle(isOn: Binding(get: { playback.isShuffled }, set: { playback.setShuffled($0) })) {
                Label("Shuffle", systemImage: "shuffle")
                    .labelStyle(.titleAndIcon)
            }
            .help("Shuffle")

            Toggle(isOn: Binding(get: { playback.repeatMode != .off }, set: { _ in playback.cycleRepeatMode() })) {
                Label("Repeat", systemImage: playback.repeatMode == .one ? "repeat.1" : "repeat")
                    .labelStyle(.titleAndIcon)
            }
            .help(repeatLabel(playback.repeatMode))
            .accessibilityValue(repeatLabel(playback.repeatMode))

            Button {
                showsQueue.toggle()
            } label: {
                Label("Up Next", systemImage: "list.bullet")
                    .labelStyle(.titleAndIcon)
            }
            .help("Up Next")
            .popover(isPresented: $showsQueue, arrowEdge: .bottom) {
                QueueList(playback: playback, content: session.content)
            }
        }
    }

    private func repeatLabel(_ mode: Playback.Queue.RepeatMode) -> String {
        switch mode {
        case .off: String(localized: "Repeat: Off")
        case .all: String(localized: "Repeat: All")
        case .one: String(localized: "Repeat: One")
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

#endif

