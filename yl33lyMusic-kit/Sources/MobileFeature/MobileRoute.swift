#if os(iOS)
import LibraryStore
import yl33lyMusicCore
import SwiftUI

enum MobileRoute: Hashable {
    case albums
    case compilations
    case artists
    case genres
    case tracks
    case album(String)
    case artist(key: String, name: String)
    case genre(String)
    case smartList(SmartList)
    case playlists
    case playlist(String)
    case radio
    case smartPlaylist(String)
    case dailyMix
    case randomSongs([String])
    case homeSections
    case settings

    func showsSamePage(as other: MobileRoute) -> Bool {
        if case .artist(let key, _) = self, case .artist(let otherKey, _) = other {
            return key == otherKey
        }
        return self == other
    }
}

extension View {
    func mobileDestinations(session: AppModel.Session, smartLists: SmartLists) -> some View {
        navigationDestination(for: MobileRoute.self) { route in
            switch route {
            case .albums:
                AlbumGridScreen(session: session, title: String(localized: "Albums"), scope: .all)
            case .compilations:
                AlbumGridScreen(session: session, title: String(localized: "Compilations"), scope: .compilations)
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
            case .smartList(.favorites):
                FavoritesScreen(session: session)
            case .smartList(.mostPlayed):
                TopSongsScreen(session: session, smartLists: smartLists)
            case .smartList(let list):
                TrackListScreen(session: session, title: list.title, source: .smartList(list, smartLists))
            case .playlists:
                PlaylistListScreen(session: session, smartLists: smartLists)
            case .playlist(let id):
                PlaylistDetailScreen(session: session, playlistID: id)
            case .radio:
                RadioScreen(session: session)
            case .dailyMix:
                DailyMixScreen(session: session)
            case .randomSongs(let ids):
                TrackListScreen(session: session, title: String(localized: "Random Songs"), source: .selection(ids))
            case .homeSections:
                HomeSectionsScreen()
            case .settings:
                SettingsScreen(session: session)
            case .smartPlaylist(let id):
                TrackListScreen(
                    session: session, title: session.smartPlaylists.definition(id)?.name ?? "", source: .smartPlaylist(id)
                )
            }
        }
    }
}
#endif

