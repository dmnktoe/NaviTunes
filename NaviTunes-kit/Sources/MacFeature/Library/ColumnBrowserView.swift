#if os(macOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI

/// The column browser above the song list: genre, artist, album. Each column narrows the ones to its right.
struct ColumnBrowserView: View {
    let browser: ColumnBrowser
    @Binding var selection: BrowserSelection

    /// A row of a column: “All” or a specific entry.
    private enum Pick: Hashable {
        case all
        case value(String)

        init(_ value: String?) { self = value.map(Pick.value) ?? .all }

        var value: String? {
            if case .value(let value) = self { value } else { nil }
        }
    }

    var body: some View {
        let artists = browser.artists(genre: selection.genre)
        let albums = browser.albums(genre: selection.genre, artistKey: selection.artistKey)

        HStack(spacing: 0) {
            column(
                String(localized: "Genres"),
                all: Self.allGenres(browser.genres.count),
                items: browser.genres.map { (id: $0, label: $0) },
                pick: Binding(get: { Pick(selection.genre) }, set: { select(genre: $0.value) })
            )
            Divider()
            column(
                String(localized: "Artists"),
                all: Self.allArtists(artists.count),
                items: artists.map { (id: $0.id, label: $0.name.isEmpty ? String(localized: "Unknown Artist") : $0.name) },
                pick: Binding(get: { Pick(selection.artistKey) }, set: { select(artistKey: $0.value) })
            )
            Divider()
            column(
                String(localized: "Albums"),
                all: Self.allAlbums(albums.count),
                items: albums.map { (id: $0.id, label: $0.name.isEmpty ? String(localized: "Unknown Album") : $0.name) },
                pick: Binding(get: { Pick(selection.albumID) }, set: { selection.albumID = $0.value })
            )
        }
    }

    // The “All” row of each column, with the number of entries.

    private static func allGenres(_ count: Int) -> String {
        count == 1 ? String(localized: "All (1 Genre)") : String(localized: "All (\(count.formatted()) Genres)")
    }

    private static func allArtists(_ count: Int) -> String {
        count == 1 ? String(localized: "All (1 Artist)") : String(localized: "All (\(count.formatted()) Artists)")
    }

    private static func allAlbums(_ count: Int) -> String {
        count == 1 ? String(localized: "All (1 Album)") : String(localized: "All (\(count.formatted()) Albums)")
    }

    private func column(
        _ title: String,
        all: String,
        items: [(id: String, label: String)],
        pick: Binding<Pick>
    ) -> some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(.bar)
            Divider()
            // Without a selection (a click into empty space) “All” applies again.
            List(selection: Binding<Pick?>(get: { pick.wrappedValue }, set: { pick.wrappedValue = $0 ?? .all })) {
                Group {
                    Text(all)
                        .tag(Pick.all)
                    ForEach(items, id: \.id) { item in
                        Text(item.label)
                            .lineLimit(1)
                            .tag(Pick.value(item.id))
                    }
                }
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 20)
            .accessibilityLabel(title)
        }
        .frame(maxWidth: .infinity)
    }

    // A new selection on the left keeps only what still matches on the right.

    private func select(genre: String?) {
        var next = selection
        next.genre = genre
        if let artistKey = next.artistKey, !browser.artists(genre: genre).contains(where: { $0.id == artistKey }) {
            next.artistKey = nil
        }
        keepAlbumIfPresent(&next)
        selection = next
    }

    private func select(artistKey: String?) {
        var next = selection
        next.artistKey = artistKey
        keepAlbumIfPresent(&next)
        selection = next
    }

    private func keepAlbumIfPresent(_ next: inout BrowserSelection) {
        if let albumID = next.albumID,
           !browser.albums(genre: next.genre, artistKey: next.artistKey).contains(where: { $0.id == albumID }) {
            next.albumID = nil
        }
    }
}
#endif
