import LibraryStore
import SwiftUI

/// Wohin die Navigation führen kann. Jeder Reiter hat seinen eigenen Stapel, alle kennen dieselben Ziele.
enum MobileRoute: Hashable {
    case albums
    case artists
    case genres
    case tracks
    case album(String)
    /// Schlüssel des Albuminterpreten (`AlbumRow.artistKey`) und sein Name für den Titel der Seite.
    case artist(key: String, name: String)
    case genre(String)
    case smartList(SmartList)
    case playlist(String)
}

extension View {
    /// Meldet die Ziele der App bei einem `NavigationStack` an.
    func mobileDestinations(session: AppModel.Session, smartLists: SmartLists) -> some View {
        navigationDestination(for: MobileRoute.self) { route in
            switch route {
            case .albums:
                AlbumGridScreen(session: session, title: "Alben", scope: .all)
            case .artists:
                ArtistListScreen(session: session)
            case .genres:
                GenreListScreen(session: session)
            case .tracks:
                TrackListScreen(session: session, title: "Titel", source: .library)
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
            }
        }
    }
}
