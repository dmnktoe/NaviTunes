#if os(iOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct SearchScreen: View {
    let session: AppModel.Session
    var activation = 0

    @State private var text = ""
    @State private var isSearching = false
    @State private var found = LibrarySearch.Results()
    @State private var genres: [GenreTile] = []

    nonisolated struct GenreTile: Sendable, Identifiable, Equatable {
        let name: String
        let coverArt: String?

        var id: String { name }
    }

    private struct Inputs: Equatable {
        var text: String
        var revision: Int
    }

    private static let artistLimit = 8
    private static let albumLimit = 30
    private static let trackLimit = 100

    var body: some View {
        Group {
            if isBrowsing {
                genreGrid
            } else {
                results
            }
        }
        .navigationTitle("Search")
        .searchable(text: $text, isPresented: $isSearching, prompt: "Artists, Albums, Songs")
        .autocorrectionDisabled()
        .onChange(of: activation) { isSearching = true }
        .task(id: session.content.revision) {
            genres = await Self.genreTiles(genres: session.content.browser.genres, albums: session.content.albums)
        }
        .task(id: Inputs(text: text, revision: session.content.revision)) {
            let query = text.trimmingCharacters(in: .whitespaces)
            guard !query.isEmpty else {
                found = LibrarySearch.Results()
                return
            }
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let result = await LibrarySearch.run(query, tracks: session.content.tracks, albums: session.content.albums)
            guard !Task.isCancelled else { return }
            found = result
        }
        .overlay {
            if isBrowsing, genres.isEmpty {
                ContentUnavailableView(
                    "Search Your Library", systemImage: "magnifyingglass",
                    description: Text("Find artists, albums and songs, even without a connection to the server.")
                )
            } else if !isBrowsing, found.query == text.trimmingCharacters(in: .whitespaces), found.isEmpty {
                ContentUnavailableView.search(text: text)
            }
        }
    }

    private var isBrowsing: Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }

    private var genreGrid: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.m) {
                if !genres.isEmpty {
                    Text("Browse Genres")
                        .font(.title2.bold())
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: Spacing.m), GridItem(.flexible(), spacing: Spacing.m)], spacing: Spacing.m) {
                    ForEach(Array(genres.enumerated()), id: \.element.id) { index, genre in
                        NavigationLink(value: MobileRoute.genre(genre.name)) {
                            GenreTileView(
                                genre: genre, color: GenreTileView.palette[index % GenreTileView.palette.count],
                                covers: session.covers
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, Spacing.l)
            .padding(.top, Spacing.s)
            .padding(.bottom, Spacing.xxl)
        }
    }

    private var results: some View {
        List {
            if !found.artists.isEmpty {
                Section("Artists") {
                    ForEach(found.artists.prefix(Self.artistLimit)) { artist in
                        NavigationLink(value: MobileRoute.artist(key: artist.id, name: artist.name)) {
                            Label(artist.name, systemImage: "music.mic")
                        }
                    }
                }
            }
            if !found.albums.isEmpty {
                Section("Albums") {
                    ScrollView(.horizontal) {
                        LazyHStack(alignment: .top, spacing: Spacing.l) {
                            ForEach(found.albums.prefix(Self.albumLimit)) { album in
                                NavigationLink(value: MobileRoute.album(album.id)) {
                                    AlbumTile(album: album, covers: session.covers)
                                        .frame(width: CoverMetric.shelf)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, Spacing.l)
                        .padding(.vertical, Spacing.s)
                    }
                    .scrollIndicators(.hidden)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                }
            }
            if !found.tracks.isEmpty {
                Section {
                    TrackRows(rows: Array(found.tracks.prefix(Self.trackLimit)), session: session)
                } header: {
                    Text("Songs")
                } footer: {
                    if found.tracks.count > Self.trackLimit {
                        Text("and \((found.tracks.count - Self.trackLimit).formatted()) more")
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    @concurrent
    private nonisolated static func genreTiles(genres: [String], albums: [AlbumRow]) async -> [GenreTile] {
        var songs: [String: Int] = [:]
        var covers: [String: (id: String, songs: Int)] = [:]
        for album in albums {
            for genre in album.genres {
                songs[genre, default: 0] += album.songCount
                if let cover = album.coverArt, album.songCount > covers[genre]?.songs ?? -1 {
                    covers[genre] = (cover, album.songCount)
                }
            }
        }
        return genres
            .sorted { (songs[$0] ?? 0, $1) > (songs[$1] ?? 0, $0) }
            .map { GenreTile(name: $0, coverArt: covers[$0]?.id) }
    }
}

private struct GenreTileView: View {
    let genre: SearchScreen.GenreTile
    let color: Color
    let covers: CoverArtCache

    static let palette: [Color] = [.pink, .orange, .indigo, .green, .red, .teal, .purple, .yellow, .blue, .mint, .brown, .cyan]
    private static let aspect: CGFloat = 1.5
    private static let shade = 0.35
    private static let imageStrength = 0.5

    var body: some View {
        color
            .overlay {
                GeometryReader { proxy in
                    CoverView(id: genre.coverArt, size: .grid, covers: covers)
                        .frame(width: proxy.size.width, height: proxy.size.width)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .opacity(Self.imageStrength)
                        .blendMode(.luminosity)
                }
            }
            .compositingGroup()
            .overlay {
                LinearGradient(colors: [.clear, .black.opacity(Self.shade)], startPoint: .center, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                Text(genre.name)
                    .font(.headline)
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .padding(Spacing.m)
            }
            .aspectRatio(Self.aspect, contentMode: .fit)
            .clipShape(.rect(cornerRadius: Radius.tile))
            .contentShape(.rect(cornerRadius: Radius.tile))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(genre.name))
            .accessibilityAddTraits(.isButton)
    }
}
#endif

