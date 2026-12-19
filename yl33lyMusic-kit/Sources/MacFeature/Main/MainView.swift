#if os(macOS)
import AppKit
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
    @State private var home = HomeArrangement()
    @State private var smartLists = SmartLists()
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var pages = LibraryPageStack()
    @State private var liveWidth = LiveWidth()
    @FocusState private var searchFocused: Bool

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            Sidebar(session: session, smartLists: smartLists)
                .navigationSplitViewColumnWidth(min: 180, ideal: 220, max: 320)
        } detail: {
            LibraryPageHost(pages: pages, session: session, search: search) { detail }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: {
                    liveWidth.update($0)
                }
                .background(WindowResizeProbe(widthModel: liveWidth))
                .toolbar {
                    ToolbarItem(placement: .navigation) {
                        HistoryButtons(pages: pages, session: session)
                    }
                    PlayerToolbar(session: session, smartLists: smartLists, pages: pages, liveWidth: liveWidth)
                    ToolbarSpacer(.fixed, placement: .primaryAction)
                    ToolbarItem(placement: .primaryAction) {
                        ToolbarViewModeSwitch(playlists: session.playlists)
                    }
                }
                .environment(\.openLibraryPage, pages.openAction)
                .overlay(alignment: .top) { NoticeBanner(center: app.notices) }
        }
        .searchable(text: $search, placement: .sidebar, prompt: "Search")
        .searchFocused($searchFocused)
        .focusedSceneValue(\.focusSearch) { searchFocused = true }
        .navigationTitle("yl33ly Music")
        .toolbar(removing: .title)
        .onChange(of: session.playlists.selection) { leaveSearch() }
        .onChange(of: WindowState.shared.rootRequests) { leaveSearch() }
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
            HomeView(session: session, smartLists: smartLists, pages: pages, home: home, liveWidth: liveWidth)
        case .music:
            MusicView(session: session)
        case .artists:
            CategoryView(kind: .artists, session: session)
        case .genres:
            CategoryView(kind: .genres, session: session)
        case .albums:
            AlbumsView(session: session)
        case .compilations:
            AlbumsView(session: session, section: .compilations)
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

private struct WindowResizeProbe: NSViewRepresentable {
    let widthModel: LiveWidth

    func makeNSView(context: Context) -> Probe {
        let view = Probe()
        view.widthModel = widthModel
        return view
    }

    func updateNSView(_ view: Probe, context: Context) {
        view.widthModel = widthModel
    }

    final class Probe: NSView {
        weak var widthModel: LiveWidth?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewWillStartLiveResize() {
            super.viewWillStartLiveResize()
            widthModel?.isResizing = true
        }

        override func viewDidEndLiveResize() {
            super.viewDidEndLiveResize()
            widthModel?.finishResize()
        }
    }
}

private struct ToolbarViewModeSwitch: View {
    let playlists: PlaylistsModel

    @AppStorage(SettingsKey.playlistCompactList, store: AppProfile.defaults) private var playlistCompactList = false
    @AppStorage(SettingsKey.musicViewMode) private var music = MusicViewMode.list
    @AppStorage(.artists) private var artists: BrowseViewMode
    @AppStorage(.genres) private var genres: BrowseViewMode
    @AppStorage(.albums) private var albums: BrowseViewMode
    @AppStorage(.compilations) private var compilations: BrowseViewMode

    var body: some View {
        let selection = playlists.selection ?? .music
        Group {
            switch selection {
            case .music:
                slots($music, available: [.list, .albumList]) { $0.title }
            case .albums:
                browse($albums, section: .albums, list: .albumList, available: [.albumList, .grid, .coverFlow])
            case .compilations:
                browse($compilations, section: .compilations, list: .albumList, available: [.albumList, .grid, .coverFlow])
            case .artists:
                browse($artists, section: .artists, list: .list, available: [.list, .grid])
            case .genres:
                browse($genres, section: .genres, list: .list, available: [.list, .grid])
            case .home, .playlists, .radio:
                fixed(.grid)
            case .smart(.mostPlayed), .server:
                fixed(.list)
            case .playlist, .smartPlaylist, .smart:
                playlistSlots
            }
        }
        .id(selection)
    }

    private var playlistSlots: some View {
        let mode = Binding<MusicViewMode>(
            get: { playlistCompactList ? .albumList : .list },
            set: { playlistCompactList = $0 == .albumList }
        )
        return slots(mode, available: [.list, .albumList]) {
            $0 == .albumList ? String(localized: "Compact List") : $0.title
        }
    }

    private func fixed(_ shown: MusicViewMode) -> some View {
        slots(.constant(shown), available: []) { $0.title }
            .disabled(true)
    }

    private func slots(_ mode: Binding<MusicViewMode>, available: Set<MusicViewMode>, title: @escaping (MusicViewMode) -> String) -> some View {
        Picker("View", selection: mode) {
            ForEach(MusicViewMode.allCases) { item in
                Label(title(item), systemImage: item.systemImage)
                    .help(title(item))
                    .accessibilityLabel(title(item))
                    .tag(item)
                    .selectionDisabled(!available.contains(item))
            }
        }
        .pickerStyle(.segmented)
    }

    private func browse(
        _ mode: Binding<BrowseViewMode>, section: BrowseSection, list: MusicViewMode, available: Set<MusicViewMode>
    ) -> some View {
        let slot = Binding<MusicViewMode>(
            get: {
                switch mode.wrappedValue {
                case .grid: .grid
                case .coverFlow: available.contains(.coverFlow) ? .coverFlow : .grid
                case .list: list
                }
            },
            set: { slot in
                switch slot {
                case .grid: mode.wrappedValue = .grid
                case .coverFlow: mode.wrappedValue = .coverFlow
                case .list, .albumList: mode.wrappedValue = .list
                }
            }
        )
        return slots(slot, available: available) { slot in
            guard available.contains(slot) else { return slot.title }
            switch slot {
            case .grid: return section.title(.grid)
            case .coverFlow: return section.title(.coverFlow)
            case .list, .albumList: return section.title(.list)
            }
        }
    }
}

#endif

