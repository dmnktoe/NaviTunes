#if os(iOS)
import LibraryStore
import NaviTunesCore
import Observation
import SwiftData
import SwiftUI

/// The app after sign-in: four tabs, with the current song floating above them.
///
/// The tab bar and the mini player sit above the content as Liquid Glass; when scrolling, the bar
/// collapses and the mini player moves into it.
struct MainTabView: View {
    let session: AppModel.Session

    @Query(sort: [SortDescriptor(\LibraryPlaylist.sortName), SortDescriptor(\LibraryPlaylist.id)])
    private var playlists: [LibraryPlaylist]

    @State private var tab = Tabs.library
    @State private var smartLists = SmartLists()
    @State private var showsNowPlaying = false

    private enum Tabs: Hashable {
        case library, playlists, settings, search
    }

    private var summaries: [PlaylistsModel.Summary] {
        playlists.map {
            PlaylistsModel.Summary(id: $0.id, name: $0.name, isReadOnly: $0.isReadOnly, trackIDs: $0.trackIDs)
        }
    }

    var body: some View {
        let content = session.content
        let playlistsModel = session.playlists

        TabView(selection: $tab) {
            Tab("Library", systemImage: "square.stack.fill", value: Tabs.library) {
                TabStack(session: session, smartLists: smartLists) {
                    LibraryHomeScreen(session: session, smartLists: smartLists)
                }
            }
            Tab("Playlists", systemImage: "music.note.list", value: Tabs.playlists) {
                TabStack(session: session, smartLists: smartLists) {
                    PlaylistListScreen(session: session)
                }
            }
            Tab("Settings", systemImage: "gearshape", value: Tabs.settings) {
                NavigationStack {
                    SettingsScreen(session: session)
                }
            }
            Tab(value: Tabs.search, role: .search) {
                TabStack(session: session, smartLists: smartLists) {
                    SearchScreen(session: session)
                }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        .tabViewBottomAccessory {
            MiniPlayerBar(session: session) { showsNowPlaying = true }
        }
        .sheet(isPresented: $showsNowPlaying) {
            NowPlayingScreen(session: session)
        }
        .smartPlaylistSheets(session: session)
        // The playlists model only knows the playlists through this query.
        .onChange(of: summaries, initial: true) { _, new in
            session.playlists.all = new
        }
        .task(id: session.content.revision) {
            await smartLists.update(from: session.content)
            await session.smartPlaylists.update()
        }
        .alert(
            "Not Saved",
            isPresented: Binding(get: { content.editError != nil }, set: { if !$0 { content.editError = nil } })
        ) {
            Button("OK") { content.editError = nil }
        } message: {
            Text(content.editError ?? "")
        }
        .alert(
            "Playlist",
            isPresented: Binding(get: { playlistsModel.error != nil }, set: { if !$0 { playlistsModel.error = nil } })
        ) {
            Button("OK") { playlistsModel.error = nil }
        } message: {
            Text(playlistsModel.error ?? "")
        }
    }
}

/// The navigation stack of a tab. Views in it jump to a destination through the `Navigator`,
/// even from menus, where a `NavigationLink` can't be placed.
@Observable
final class Navigator {
    var path: [MobileRoute] = []

    func show(_ route: MobileRoute) {
        path.append(route)
    }
}

private struct TabStack<Root: View>: View {
    let session: AppModel.Session
    let smartLists: SmartLists
    let root: Root

    @State private var navigator = Navigator()

    init(session: AppModel.Session, smartLists: SmartLists, @ViewBuilder root: () -> Root) {
        self.session = session
        self.smartLists = smartLists
        self.root = root()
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
