import LibraryStore
import SwiftUI

/// Was im Spaltenbrowser ausgewählt ist. `nil` bedeutet „Alle“.
struct BrowserSelection: Hashable {
    var genre: String?
    var artistKey: String?
    var albumID: String?

    var isEmpty: Bool { genre == nil && artistKey == nil && albumID == nil }
}

/// Der Spaltenbrowser über der Titelliste: Genre, Interpret, Album. Jede Spalte schränkt die rechts davon ein.
struct ColumnBrowserView: View {
    let browser: ColumnBrowser
    @Binding var selection: BrowserSelection

    /// Eine Zeile einer Spalte: „Alle“ oder ein bestimmter Eintrag.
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
                "Genres",
                all: "Alle (\(Formats.count(browser.genres.count, one: "Genre", many: "Genres")))",
                items: browser.genres.map { (id: $0, label: $0) },
                pick: Binding(get: { Pick(selection.genre) }, set: { select(genre: $0.value) })
            )
            Divider()
            column(
                "Interpreten",
                all: "Alle (\(Formats.count(artists.count, one: "Interpret", many: "Interpreten")))",
                items: artists.map { (id: $0.id, label: $0.name.isEmpty ? "Unbekannter Interpret" : $0.name) },
                pick: Binding(get: { Pick(selection.artistKey) }, set: { select(artistKey: $0.value) })
            )
            Divider()
            column(
                "Alben",
                all: "Alle (\(Formats.count(albums.count, one: "Album", many: "Alben")))",
                items: albums.map { (id: $0.id, label: $0.name.isEmpty ? "Unbekanntes Album" : $0.name) },
                pick: Binding(get: { Pick(selection.albumID) }, set: { selection.albumID = $0.value })
            )
        }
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
            // Ohne Auswahl (Klick ins Leere) gilt wieder „Alle“.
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

    // Eine neue Auswahl links behält rechts nur, was dazu noch passt.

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
