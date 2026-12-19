#if os(iOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct ArtistListScreen: View {
    let session: AppModel.Session

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(SettingsKey.showFeaturedOnlyArtists, store: AppProfile.defaults) private var showFeaturedOnlyArtists = true
    @AppStorage(SettingsKey.mobileArtistLayout) private var layout = CollectionLayout.list
    @AppStorage(SettingsKey.mobileAlbumColumns) private var compactColumns = GridColumns.automatic
    @AppStorage(SettingsKey.mobileAlbumColumnsRegular) private var regularColumns = GridColumns.automatic
    @State private var sections: [LetterSection<ColumnBrowser.Artist>] = []
    @State private var isReady = false
    @State private var query = ""

    private struct LoadKey: Equatable {
        let revision: Int
        let includeGuests: Bool
        let query: String
    }

    var body: some View {
        Group {
            switch layout {
            case .list: list
            case .grid: grid
            }
        }
        .navigationTitle("Artists")
        .searchable(text: $query, prompt: "Search Artists")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                let other: CollectionLayout = layout == .grid ? .list : .grid
                Button(other.title, systemImage: other.systemImage) {
                    withAnimation(reduceMotion ? nil : Motion.standard) { layout = other }
                }
            }
        }
        .task(id: LoadKey(revision: session.content.revision, includeGuests: showFeaturedOnlyArtists, query: query)) {
            let artists = session.content.browser.artists(includingFeaturedOnly: showFeaturedOnlyArtists)
            let loaded = await Self.load(artists.filter {
                query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                $0.name.localizedCaseInsensitiveContains(query)
            })
            guard !Task.isCancelled else { return }
            sections = loaded
            isReady = true
        }
        .overlay {
            if isReady, sections.isEmpty {
                ContentUnavailableView("No Artists", systemImage: "music.mic")
            }
        }
    }

    private var list: some View {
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
                                Text(name(of: artist))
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
    }

    private var grid: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: columns, alignment: .leading, spacing: Spacing.xl) {
                    ForEach(sections) { section in
                        Section {
                            ForEach(section.items) { artist in
                                NavigationLink(value: MobileRoute.artist(key: artist.id, name: artist.name)) {
                                    ArtistGridCell(
                                        name: name(of: artist),
                                        coverID: session.content.artistCovers.coverArt(artistKey: artist.id),
                                        covers: session.covers
                                    )
                                }
                                .buttonStyle(PressStyle())
                            }
                        } header: {
                            LetterHeader(letter: section.letter)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(section.letter)
                        }
                    }
                }
                .padding(.leading, Spacing.l)
                .padding(.trailing, sections.count > 1 ? Spacing.l + LetterScrubber.width : Spacing.l)
                .padding(.bottom, Spacing.xl)
            }
            .overlay(alignment: .trailing) {
                if sections.count > 1 {
                    LetterScrubber(letters: sections.map(\.letter)) { letter in
                        proxy.scrollTo(letter, anchor: .top)
                    }
                    .padding(.trailing, Spacing.xxs)
                }
            }
        }
    }

    private var columns: [GridItem] {
        let chosen = sizeClass == .regular ? regularColumns : compactColumns
        let count = chosen > GridColumns.automatic ? chosen : (sizeClass == .regular ? Self.regularColumns : Self.compactColumns)
        return GridColumns.items(count, spacing: Spacing.m)
    }

    private func name(of artist: ColumnBrowser.Artist) -> String {
        artist.name.isEmpty ? String(localized: "Unknown Artist") : artist.name
    }

    private static let compactColumns = 3
    private static let regularColumns = 5

    @concurrent
    private nonisolated static func load(_ artists: [ColumnBrowser.Artist]) async -> [LetterSection<ColumnBrowser.Artist>] {
        LetterIndex.sections(artists) { $0.sortName }
    }
}

private struct ArtistGridCell: View {
    let name: String
    let coverID: String?
    let covers: CoverArtCache

    @Environment(\.showsTileTitles) private var showsTitles

    var body: some View {
        VStack(spacing: Spacing.s) {
            ArtistImage(id: coverID, size: .grid, covers: covers)
                .aspectRatio(1, contentMode: .fit)
                .elevation(.tile)
            if showsTitles {
                Text(verbatim: name)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: name), isEnabled: !showsTitles)
        .accessibilityAddTraits(.isButton)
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

