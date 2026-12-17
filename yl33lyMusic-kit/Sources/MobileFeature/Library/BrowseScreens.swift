#if os(iOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct ArtistListScreen: View {
    let session: AppModel.Session

    @State private var sections: [LetterSection<ColumnBrowser.Artist>] = []
    @State private var isReady = false

    var body: some View {
        List {
            ForEach(sections) { section in
                Section {
                    ForEach(section.items) { artist in
                        NavigationLink(value: MobileRoute.artist(key: artist.id, name: artist.name)) {
                            HStack(spacing: Spacing.m) {
                                ArtistImage(
                                    id: session.content.artistCovers.coverArt(artistKey: artist.id), size: .thumbnail,
                                    covers: session.covers
                                )
                                .frame(width: CoverMetric.row, height: CoverMetric.row)
                                Text(artist.name.isEmpty ? String(localized: "Unknown Artist") : artist.name)
                                    .lineLimit(1)
                            }
                        }
                    }
                } header: {
                    LetterHeader(letter: section.letter)
                }
                .sectionIndexLabel(section.letter)
            }
        }
        .listStyle(.plain)
        .listSectionIndexVisibility(.visible)
        .navigationTitle("Artists")
        .task(id: session.content.revision) {
            sections = await Self.load(session.content.browser)
            isReady = true
        }
        .overlay {
            if isReady, sections.isEmpty {
                ContentUnavailableView("No Artists", systemImage: "music.mic")
            }
        }
    }

    @concurrent
    private nonisolated static func load(_ browser: ColumnBrowser) async -> [LetterSection<ColumnBrowser.Artist>] {
        LetterIndex.sections(browser.artists(genre: nil)) { $0.sortName }
    }
}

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

