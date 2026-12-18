#if os(macOS)
import LibraryStore
import yl33lyMusicCore
import SwiftUI

struct CategoryView: View {
    enum Kind {
        case artists
        case genres

        var title: String {
            switch self {
            case .artists: String(localized: "Artists")
            case .genres: String(localized: "Genres")
            }
        }

        var allTitle: String {
            switch self {
            case .artists: String(localized: "All Artists")
            case .genres: String(localized: "All Genres")
            }
        }

        var section: BrowseSection {
            switch self {
            case .artists: .artists
            case .genres: .genres
            }
        }
    }

    let kind: Kind
    let session: AppModel.Session

    @AppStorage(SettingsKey.showFeaturedOnlyArtists, store: AppProfile.defaults) private var showFeaturedOnlyArtists = true
    @AppStorage private var mode: BrowseViewMode
    @State private var picked: String?
    @AppStorage("categoryBrowserWidth") private var browserWidth = Self.browserIdeal
    @State private var dragStart: Double?
    @Environment(\.openLibraryPage) private var openPage

    private var content: LibraryContent { session.content }

    private struct Item: Identifiable, Hashable {
        var id: String
        var name: String
    }

    private var artists: [ColumnBrowser.Artist] {
        content.browser.artists(includingFeaturedOnly: showFeaturedOnlyArtists)
    }

    private var items: [Item] {
        switch kind {
        case .artists:
            artists.map { Item(id: $0.id, name: $0.name.isEmpty ? String(localized: "Unknown Artist") : $0.name) }
        case .genres:
            content.browser.genres.map { Item(id: $0, name: $0) }
        }
    }

    init(kind: Kind, session: AppModel.Session) {
        self.kind = kind
        self.session = session
        _mode = AppStorage(kind.section)
    }

    var body: some View {
        Group {
            switch (mode, kind) {
            case (.grid, .artists), (.coverFlow, .artists):
                ArtistCardsView(
                    session: session, artists: artists, showFeaturedOnlyArtists: $showFeaturedOnlyArtists, onReveal: reveal
                )
            case (.grid, .genres), (.coverFlow, .genres):
                GenreTilesView(session: session, onReveal: reveal)
            case (.list, _):
                list
            }
        }
        .onChange(of: showFeaturedOnlyArtists) {
            if kind == .artists, let picked, !artists.contains(where: { $0.id == picked }) {
                self.picked = nil
            }
        }
    }

    private var list: some View {
        HStack(spacing: 0) {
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
                        .background(LegacyScroller())
                    ForEach(items) { item in
                        Text(item.name)
                            .lineLimit(1)
                            .tag(item.id)
                    }
                }
                .listStyle(.inset)
                .symbolContextMenu(forSelectionType: String.self) { ids in
                    if let key = artistKey(ids) {
                        Button("Show Artist", systemImage: TrackMenuIcon.artist) { openArtist(key) }
                    }
                } primaryAction: { ids in
                    if let key = artistKey(ids) { openArtist(key) }
                }
                if kind == .artists {
                    StatusBar(text: StatusBar.artistCount(artists.count, isLoaded: content.isLoaded),
                              showFeaturedOnlyArtists: $showFeaturedOnlyArtists)
                }
            }
            .frame(width: browserWidth)
            Divider()
                .overlay {
                    Color.clear
                        .frame(width: Self.handleWidth)
                        .contentShape(.rect)
                        .pointerStyle(.columnResize)
                        .gesture(resize)
                }
            TrackListView(
                content: content, playback: session.playback, playlists: session.playlists, filter: filter,
                section: kind.section, onReveal: reveal
            )
        }
    }

    private static let all = "\u{1F}alle"
    private static let browserIdeal = 220.0
    private static let browserRange = 160.0...480.0
    private static let handleWidth: CGFloat = 8

    private var resize: some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { drag in
                let start = dragStart ?? browserWidth
                dragStart = start
                browserWidth = min(max(start + drag.translation.width, Self.browserRange.lowerBound), Self.browserRange.upperBound)
            }
            .onEnded { _ in dragStart = nil }
    }

    private var filter: TrackFilter {
        switch kind {
        case .artists: TrackFilter(artistKey: picked)
        case .genres: TrackFilter(genre: picked)
        }
    }

    private func artistKey(_ ids: Set<String>) -> String? {
        guard kind == .artists, ids.count == 1, let id = ids.first, id != Self.all else { return nil }
        return id
    }

    private func openArtist(_ key: String) {
        if let openPage {
            openPage(.artist(key))
        } else {
            reveal(BrowserSelection(artistKey: key))
        }
    }

    private func reveal(_ selection: BrowserSelection) {
        session.playlists.reveal = selection
        session.playlists.selection = .music
    }
}
#endif

