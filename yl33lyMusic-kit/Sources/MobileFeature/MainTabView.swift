#if os(iOS)
import LibraryStore
import LNPopupUI
import NowPlayingShare
import yl33lyMusicCore
import Observation
import SwiftData
import SwiftUI

struct MainTabView: View {
    let session: AppModel.Session
    @Binding var widgetLink: WidgetLink?

    @Query(sort: [SortDescriptor(\LibraryPlaylist.sortName), SortDescriptor(\LibraryPlaylist.id)])
    private var playlists: [LibraryPlaylist]

    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var tab = Tabs.library
    @State private var smartLists = SmartLists()
    @State private var isPlayerOpen = false
    @State private var awaitsPlayer = false
    @State private var libraryNavigator = Navigator()
    @State private var searchActivation = 0
    @State private var barMenu = PopupBarMenu()
    @AppStorage(SettingsKey.mobilePlayerProgress) private var showsBarProgress = false
    private enum Tabs: Hashable {
        case library, playlists, favorites, settings, search
        case albums, compilations, artists, songs, genres, radio
        case playlist(String)
    }

    private var summaries: [PlaylistsModel.Summary] {
        playlists.map {
            PlaylistsModel.Summary(id: $0.id, name: $0.name, isReadOnly: $0.isReadOnly, trackIDs: $0.trackIDs)
        }
    }

    private var isPlayerBarPresented: Binding<Bool> {
        Binding(get: { session.hasPlayer }, set: { _ in })
    }

    var body: some View {
        tabs
        .tabViewStyle(.sidebarAdaptable)
        .tabBarMinimizeBehavior(.onScrollDown)
        .popup(isBarPresented: isPlayerBarPresented, isPopupOpen: $isPlayerOpen) {
            PlayerPopup(session: session) { isPlayerOpen = false }
                .environment(Navigator { route in showInLibrary(route) })
        }
        .popupCloseButtonStyle(.none)
        .popupBarProgressViewStyle(showsBarProgress ? .bottom : .none)
        .popupBarCustomizer { bar in
            bar.tintColor = .label
            barMenu.install(on: bar) { session.endPlayback() }
        }
        .smartPlaylistSheets(session: session)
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
            tab = .settings
        }
    }

    private var tabs: some View {
        TabView(selection: tabSelection) {
            Tab("Library", systemImage: "square.stack.fill", value: Tabs.library) {
                TabStack(session: session, smartLists: smartLists, navigator: libraryNavigator) {
                    LibraryHomeScreen(session: session, smartLists: smartLists)
                }
            }
            Tab("Playlists", systemImage: "music.note.list", value: Tabs.playlists) {
                stack { PlaylistListScreen(session: session, smartLists: smartLists) }
            }
            Tab("Favorites", systemImage: "heart.fill", value: Tabs.favorites) {
                stack { FavoritesScreen(session: session) }
            }
            Tab("More", systemImage: "ellipsis.circle", value: Tabs.settings) {
                NavigationStack {
                    SettingsScreen(session: session)
                }
            }
            Tab(value: Tabs.search, role: .search) {
                stack { SearchScreen(session: session, activation: searchActivation) }
            }
            if sizeClass == .regular {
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
            Tab("Albums", systemImage: "square.stack", value: Tabs.albums) {
                stack { AlbumGridScreen(session: session, title: String(localized: "Albums"), scope: .all) }
            }
            Tab("Compilations", systemImage: "person.2.crop.square.stack", value: Tabs.compilations) {
                stack {
                    AlbumGridScreen(session: session, title: String(localized: "Compilations"), scope: .compilations)
                }
            }
            Tab("Artists", systemImage: "music.mic", value: Tabs.artists) {
                stack { ArtistListScreen(session: session) }
            }
            Tab("Songs", systemImage: "music.note", value: Tabs.songs) {
                stack { TrackListScreen(session: session, title: String(localized: "Songs"), source: .library) }
            }
            Tab("Genres", systemImage: "guitars", value: Tabs.genres) {
                stack { GenreListScreen(session: session) }
            }
            Tab("Radio", systemImage: "dot.radiowaves.left.and.right", value: Tabs.radio) {
                stack { RadioScreen(session: session) }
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

private struct TabStack<Root: View>: View {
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

