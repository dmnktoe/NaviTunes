#if os(iOS)
import LibraryStore
import LNPopupUI
import NowPlayingShare
import yl33lyMusicCore
import Observation
import SwiftData
import SwiftUI
import UIKit

struct MainTabView: View {
    let session: AppModel.Session
    @Binding var widgetLink: WidgetLink?

    @Query(sort: [SortDescriptor(\LibraryPlaylist.sortName), SortDescriptor(\LibraryPlaylist.id)])
    private var playlists: [LibraryPlaylist]

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var tab = Tabs.home
    @State private var smartLists = SmartLists()
    @State private var isPlayerOpen = false
    @State private var awaitsPlayer = false
    @State private var libraryNavigator = Navigator()
    @State private var searchActivation = 0
    @State private var barMenu = PopupBarMenu()
    @State private var songInfo = SongInfoPresenter()
    @AppStorage(SettingsKey.mobilePlayerProgress) private var showsBarProgress = false
    @AppStorage(SettingsKey.mobileTabs) private var tabChoice = TabChoice.standard
    private enum Tabs: Hashable {
        case home, library, search
        case page(LibraryPage)
        case playlist(String)
    }

    private var summaries: [PlaylistsModel.Summary] {
        playlists.map {
            PlaylistsModel.Summary(id: $0.id, name: $0.name, isReadOnly: $0.isReadOnly, trackIDs: $0.trackIDs)
        }
    }

    private var showsLibrarySidebar: Bool {
        UIDevice.current.userInterfaceIdiom == .pad && sizeClass == .regular
    }

    private var visibleTabPages: [LibraryPage] {
        showsLibrarySidebar ? tabChoice.pages : Array(tabChoice.pages.prefix(TabChoice.compactLimit))
    }

    @ViewBuilder
    private var styledTabs: some View {
        if showsLibrarySidebar {
            tabs.tabViewStyle(.sidebarAdaptable)
        } else {
            tabs.tabViewStyle(.tabBarOnly)
        }
    }

    private var isPlayerBarPresented: Binding<Bool> {
        Binding(get: { session.hasPlayer }, set: { _ in })
    }

    var body: some View {
        styledTabs
        .environment(songInfo)
        .tabBarMinimizeBehavior(.onScrollDown)
        .scrollEdgeEffectStyle(.soft, for: .bottom)
        .popup(isBarPresented: isPlayerBarPresented, isPopupOpen: $isPlayerOpen) {
            PlayerPopup(session: session) { isPlayerOpen = false }
                .environment(Navigator { route in showInLibrary(route) })
                .environment(songInfo)
        }
        .popupCloseButtonStyle(.none)
        .popupBarProgressViewStyle(showsBarProgress ? .bottom : .none)
        .popupBarCustomizer { bar in
            bar.tintColor = .label
            barMenu.install(on: bar) { session.endPlayback() }
        }
        .smartPlaylistSheets(session: session)
        .songInfoSheet(session: session, presenter: songInfo)
        .onChange(of: summaries, initial: true) { _, new in
            session.playlists.all = new
        }
        .task(id: session.content.revision) {
            await smartLists.update(from: session.content)
            await session.smartPlaylists.update()
        }
        .onChange(of: widgetLink, initial: true) { _, link in
            guard let link else { return }
            widgetLink = nil
            open(link)
        }
        .onChange(of: session.hasPlayer) { _, hasPlayer in
            guard hasPlayer, awaitsPlayer else { return }
            awaitsPlayer = false
            isPlayerOpen = true
        }
        .task(id: awaitsPlayer) {
            guard awaitsPlayer else { return }
            try? await Task.sleep(for: Self.playerWait)
            awaitsPlayer = false
        }
        .onChange(of: session.playback.notices.pendingAction, initial: true) { _, action in
            guard action == .signIn else { return }
            session.playback.notices.pendingAction = nil
            isPlayerOpen = false
            showInLibrary(.settings)
        }
        .onChange(of: visibleTabPages) {
            if case .page(let page) = tab, !visibleTabPages.contains(page), !showsLibrarySidebar || page == .settings {
                if page == .settings {
                    showInLibrary(.settings)
                } else {
                    tab = .library
                }
            }
        }
    }

    private var tabs: some View {
        TabView(selection: tabSelection) {
            Tab("Home", systemImage: "music.note.house.fill", value: Tabs.home) {
                stack { LibraryHomeScreen(session: session, smartLists: smartLists) }
            }
            Tab("Library", systemImage: "square.stack.fill", value: Tabs.library) {
                TabStack(session: session, smartLists: smartLists, navigator: libraryNavigator) {
                    LibraryBrowseScreen(session: session)
                }
            }
            ForEach(visibleTabPages) { page in
                Tab(page.title, systemImage: page.systemImage, value: Tabs.page(page)) {
                    stack { screen(for: page) }
                }
            }
            Tab(value: Tabs.search, role: .search) {
                stack { SearchScreen(session: session, activation: searchActivation) }
            }
            if showsLibrarySidebar {
                sidebarSections
            }
        }
    }

    private var tabSelection: Binding<Tabs> {
        Binding(
            get: { tab },
            set: { selected in
                if selected == .search, tab == .search { searchActivation += 1 }
                tab = selected
            }
        )
    }

    @TabContentBuilder<Tabs>
    private var sidebarSections: some TabContent<Tabs> {
        TabSection("Library") {
            ForEach(LibraryPage.allCases.filter { $0 != .settings && !tabChoice.pages.contains($0) }) { page in
                Tab(page.title, systemImage: page.systemImage, value: Tabs.page(page)) {
                    stack { screen(for: page) }
                }
            }
        }
        .defaultVisibility(.hidden, for: .tabBar)
        TabSection("Playlists") {
            ForEach(session.playlists.all) { playlist in
                Tab(playlist.name, systemImage: "music.note.list", value: Tabs.playlist(playlist.id)) {
                    stack { PlaylistDetailScreen(session: session, playlistID: playlist.id) }
                }
            }
        }
        .defaultVisibility(.hidden, for: .tabBar)
    }

    @ViewBuilder
    private func screen(for page: LibraryPage) -> some View {
        switch page {
        case .playlists: PlaylistListScreen(session: session, smartLists: smartLists)
        case .albums: AlbumGridScreen(session: session, title: String(localized: "Albums"), scope: .all)
        case .compilations: AlbumGridScreen(session: session, title: String(localized: "Compilations"), scope: .compilations)
        case .artists: ArtistListScreen(session: session)
        case .songs: TrackListScreen(session: session, title: String(localized: "Songs"), source: .library)
        case .genres: GenreListScreen(session: session)
        case .radio: RadioScreen(session: session)
        case .settings: SettingsScreen(session: session)
        }
    }

    private func stack<Root: View>(@ViewBuilder _ root: () -> Root) -> TabStack<Root> {
        TabStack(session: session, smartLists: smartLists, root: root)
    }

    private func open(_ link: WidgetLink) {
        switch link {
        case .nowPlaying:
            if session.hasPlayer {
                isPlayerOpen = true
            } else {
                awaitsPlayer = true
            }
        case .mostPlayed:
            showInLibrary(.smartList(.mostPlayed))
        case .album(let id):
            showInLibrary(.album(id))
        }
    }

    private func showInLibrary(_ route: MobileRoute) {
        isPlayerOpen = false
        tab = .library
        libraryNavigator.show(route)
    }

    private static let playerWait: Duration = .seconds(3)
}

@Observable
final class Navigator {
    var path: [MobileRoute] = []

    @ObservationIgnored private let forward: ((MobileRoute) -> Void)?

    init(forward: ((MobileRoute) -> Void)? = nil) {
        self.forward = forward
    }

    func show(_ route: MobileRoute) {
        if let forward {
            forward(route)
        } else if path.last?.showsSamePage(as: route) != true {
            path.append(route)
        }
    }
}

struct TabStack<Root: View>: View {
    let session: AppModel.Session
    let smartLists: SmartLists
    let root: Root

    @State private var navigator: Navigator

    init(session: AppModel.Session, smartLists: SmartLists, navigator: Navigator = Navigator(), @ViewBuilder root: () -> Root) {
        self.session = session
        self.smartLists = smartLists
        self.root = root()
        _navigator = State(initialValue: navigator)
    }

    var body: some View {
        @Bindable var navigator = navigator

        NavigationStack(path: $navigator.path) {
            root.mobileDestinations(session: session, smartLists: smartLists)
        }
        .environment(navigator)
    }
}
#endif

