import LibraryStore
import SwiftUI

/// Alle Albuminterpreten, alphabetisch.
struct ArtistListScreen: View {
    let session: AppModel.Session

    @State private var artists: [ColumnBrowser.Artist] = []
    @State private var isReady = false

    var body: some View {
        List(artists) { artist in
            NavigationLink(value: MobileRoute.artist(key: artist.id, name: artist.name)) {
                Text(artist.name.isEmpty ? "Unbekannter Interpret" : artist.name)
            }
        }
        .listStyle(.plain)
        .navigationTitle("Interpreten")
        .task(id: session.content.revision) {
            artists = await Self.load(session.content.browser)
            isReady = true
        }
        .overlay {
            if isReady, artists.isEmpty {
                ContentUnavailableView("Keine Interpreten", systemImage: "music.mic")
            }
        }
    }

    @concurrent
    private nonisolated static func load(_ browser: ColumnBrowser) async -> [ColumnBrowser.Artist] {
        browser.artists(genre: nil)
    }
}

/// Alle Genres, alphabetisch. Ein Genre führt zu seinen Alben.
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
                ContentUnavailableView("Keine Genres", systemImage: "guitars")
            }
        }
    }
}
