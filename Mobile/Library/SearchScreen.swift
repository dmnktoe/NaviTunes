import DesignTokens
import LibraryStore
import NaviTunesUI
import SwiftUI

/// Durchsucht die lokale Mediathek nach Interpreten, Alben und Titeln. Mehrere Wörter müssen alle
/// vorkommen; Groß- und Kleinschreibung und Akzente spielen keine Rolle.
struct SearchScreen: View {
    let session: AppModel.Session

    @State private var text = ""
    @State private var found = Found()

    nonisolated struct Found: Sendable {
        var query = ""
        var artists: [ColumnBrowser.Artist] = []
        var albums: [AlbumRow] = []
        var tracks: [TrackRow] = []
        /// So viele Titel passen insgesamt; gezeigt werden höchstens `trackLimit`.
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
                Section("Interpreten") {
                    ForEach(found.artists) { artist in
                        NavigationLink(value: MobileRoute.artist(key: artist.id, name: artist.name)) {
                            Label(artist.name, systemImage: "music.mic")
                        }
                    }
                }
            }
            if !found.albums.isEmpty {
                Section("Alben") {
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
                    Text("Titel")
                } footer: {
                    if found.trackTotal > found.tracks.count {
                        Text("und \((found.trackTotal - found.tracks.count).formatted()) weitere")
                    }
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle("Suchen")
        .searchable(text: $text, prompt: "Interpreten, Alben, Titel")
        .autocorrectionDisabled()
        // Jede Eingabe bricht die vorige Suche ab; die kurze Pause spart die Rechnung für halbe Wörter.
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
                    "Mediathek durchsuchen", systemImage: "magnifyingglass",
                    description: Text("Finde Interpreten, Alben und Titel – auch ohne Verbindung zum Server.")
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
