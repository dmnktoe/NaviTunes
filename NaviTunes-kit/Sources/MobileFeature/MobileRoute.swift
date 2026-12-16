#if os(iOS)
import LibraryStore
import NaviTunesCore
import SwiftUI

/// Where navigation can lead. Each tab has its own stack; all of them know the same destinations.
enum MobileRoute: Hashable {
    case albums
    case artists
    case genres
    case tracks
    case album(String)
    /// Key of the album artist (`AlbumRow.artistKey`) and their name for the page title.
    case artist(key: String, name: String)
    case genre(String)
    case smartList(SmartList)
    case playlist(String)
    case radio
    /// A smart playlist defined on this device (`SmartPlaylistDefinition.id`).
    case smartPlaylist(String)
}

extension View {
    /// Registers the app's destinations with a `NavigationStack`.
    func mobileDestinations(session: AppModel.Session, smartLists: SmartLists) -> some View {
        navigationDestination(for: MobileRoute.self) { route in
            switch route {
            case .albums:
                AlbumGridScreen(session: session, title: String(localized: "Albums"), scope: .all)
            case .artists:
                ArtistListScreen(session: session)
            case .genres:
                GenreListScreen(session: session)
            case .tracks:
                TrackListScreen(session: session, title: String(localized: "Songs"), source: .library)
            case .album(let id):
                AlbumDetailScreen(session: session, albumID: id)
            case .artist(let key, let name):
                AlbumGridScreen(session: session, title: name, scope: .artist(key))
            case .genre(let name):
                AlbumGridScreen(session: session, title: name, scope: .genre(name))
            case .smartList(let list):
                TrackListScreen(session: session, title: list.title, source: .smartList(list, smartLists))
            case .playlist(let id):
                PlaylistDetailScreen(session: session, playlistID: id)
            case .radio:
                RadioScreen(session: session)
            case .smartPlaylist(let id):
                TrackListScreen(
                    session: session, title: session.smartPlaylists.definition(id)?.name ?? "", source: .smartPlaylist(id)
                )
            }
        }
    }
}
#endif
