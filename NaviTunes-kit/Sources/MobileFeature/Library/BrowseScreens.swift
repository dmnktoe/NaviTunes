#if os(iOS)
import LibraryStore
import NaviTunesCore
import SwiftUI

/// All album artists, alphabetically.
struct ArtistListScreen: View {
    let session: AppModel.Session

    @State private var artists: [ColumnBrowser.Artist] = []
    @State private var isReady = false

    var body: some View {
        List(artists) { artist in
            NavigationLink(value: MobileRoute.artist(key: artist.id, name: artist.name)) {
                Text(artist.name.isEmpty ? String(localized: "Unknown Artist") : artist.name)
            }
        }
        .listStyle(.plain)
        .navigationTitle("Artists")
        .task(id: session.content.revision) {
            artists = await Self.load(session.content.browser)
            isReady = true
        }
        .overlay {
            if isReady, artists.isEmpty {
                ContentUnavailableView("No Artists", systemImage: "music.mic")
            }
        }
    }

    @concurrent
    private nonisolated static func load(_ browser: ColumnBrowser) async -> [ColumnBrowser.Artist] {
        browser.artists(genre: nil)
    }
}

/// All genres, alphabetically. A genre leads to its albums.
struct GenreListScreen: View {
    let session: AppModel.Session

    var body: some View {
        let genres = session.content.browser.genres
        List(genres, id: \.self) { genre in
            NavigationLink(value: MobileRoute.genre(genre)) {
                Text(genre)
            }
        }
        .listStyle(.plain)
        .navigationTitle("Genres")
        .overlay {
            if session.content.isLoaded, genres.isEmpty {
                ContentUnavailableView("No Genres", systemImage: "guitars")
            }
        }
    }
}
#endif
