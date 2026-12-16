import LibraryStore
import SwiftUI

/// „Interpreten“ und „Genres“ in der Seitenleiste: links die Liste, rechts deren Titel.
struct CategoryView: View {
    enum Kind {
        case artists
        case genres

        var title: String {
            switch self {
            case .artists: "Interpreten"
            case .genres: "Genres"
            }
        }

        var allTitle: String {
            switch self {
            case .artists: "Alle Interpreten"
            case .genres: "Alle Genres"
            }
        }
    }

    let kind: Kind
    let session: AppModel.Session
    @Binding var search: String

    /// `nil` ist „Alle“.
    @State private var picked: String?

    private var content: LibraryContent { session.content }

    private struct Item: Identifiable, Hashable {
        var id: String
        var name: String
    }

    private var items: [Item] {
        switch kind {
        case .artists:
            content.browser.artists(genre: nil).map { Item(id: $0.id, name: $0.name.isEmpty ? "Unbekannter Interpret" : $0.name) }
        case .genres:
            content.browser.genres.map { Item(id: $0, name: $0) }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            // Fester Kopf wie bei der Titelliste daneben: Ohne ihn rollte die Liste unter die Kopfleiste.
            VStack(spacing: 0) {
                Text(kind.title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .frame(height: 27)
                Divider()
                List(selection: Binding(get: { picked ?? Self.all }, set: { picked = $0 == Self.all ? nil : $0 })) {
                    Text(kind.allTitle)
                        .fontWeight(.semibold)
                        .tag(Self.all)
                    ForEach(items) { item in
                        Text(item.name)
                            .lineLimit(1)
                            .tag(item.id)
                    }
                }
                .listStyle(.inset)
            }
            .frame(width: 220)
            Divider()
            TrackListView(
                content: content, playback: session.playback, playlists: session.playlists, filter: filter, onReveal: reveal
            )
        }
    }

    private static let all = "\u{1F}alle"

    private var filter: TrackFilter {
        switch kind {
        case .artists: TrackFilter(search: search, artistKey: picked)
        case .genres: TrackFilter(search: search, genre: picked)
        }
    }

    private func reveal(_ selection: BrowserSelection) {
        session.playlists.reveal = selection
        session.playlists.selection = .music
    }
}
