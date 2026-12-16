#if os(iOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI
import Tokens

/// Searches the local library for artists, albums and songs. All words must match; case and
/// accents don't matter.
struct SearchScreen: View {
    let session: AppModel.Session

    @State private var text = ""
    @State private var found = Found()

    nonisolated struct Found: Sendable {
        var query = ""
        var artists: [ColumnBrowser.Artist] = []
        var albums: [AlbumRow] = []
        var tracks: [TrackRow] = []
        /// This many tracks match in total; at most `trackLimit` are shown.
        var trackTotal = 0

        var isEmpty: Bool { artists.isEmpty && albums.isEmpty && tracks.isEmpty }
    }

    private struct Inputs: Equatable {
        var text: String
        var revision: Int
    }

    private nonisolated static let trackLimit = 100

    var body: some View {
        List {
            if !found.artists.isEmpty {
                Section("Artists") {
                    ForEach(found.artists) { artist in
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
                            ForEach(found.albums) { album in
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
                    TrackRows(rows: found.tracks, session: session)
                } header: {
                    Text("Songs")
                } footer: {
                    if found.trackTotal > found.tracks.count {
                        Text("and \((found.trackTotal - found.tracks.count).formatted()) more")
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Search")
        .searchable(text: $text, prompt: "Artists, Albums, Songs")
        .autocorrectionDisabled()
        // Every keystroke cancels the previous search; the short pause saves the work for half-typed words.
        .task(id: Inputs(text: text, revision: session.content.revision)) {
            let query = text.trimmingCharacters(in: .whitespaces)
            guard !query.isEmpty else {
                found = Found()
                return
            }
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let result = await Self.search(
                query, tracks: session.content.tracks, albums: session.content.albums, browser: session.content.browser
            )
            guard !Task.isCancelled else { return }
            found = result
        }
        .overlay {
            if text.trimmingCharacters(in: .whitespaces).isEmpty {
                ContentUnavailableView(
                    "Search Your Library", systemImage: "magnifyingglass",
                    description: Text("Find artists, albums and songs, even without a connection to the server.")
                )
            } else if found.query == text.trimmingCharacters(in: .whitespaces), found.isEmpty {
                ContentUnavailableView.search(text: text)
            }
        }
    }

    @concurrent
    private nonisolated static func search(
        _ query: String, tracks: [TrackRow], albums: [AlbumRow], browser: ColumnBrowser
    ) async -> Found {
        let filter = TrackFilter(search: query)
        let words = SortKey.fold(query).split(whereSeparator: \.isWhitespace).map(String.init)
        let matchingTracks = filter.apply(to: tracks).sorted(using: TrackSort(.title))
        let artists = browser.artists(genre: nil).filter { artist in
            let name = SortKey.fold(artist.name)
            return words.allSatisfy { name.contains($0) }
        }
        return Found(
            query: query,
            artists: Array(artists.prefix(8)),
            albums: Array(filter.apply(to: albums).prefix(30)),
            tracks: Array(matchingTracks.prefix(trackLimit)),
            trackTotal: matchingTracks.count
        )
    }
}
#endif
