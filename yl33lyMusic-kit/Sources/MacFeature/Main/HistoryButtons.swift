#if os(macOS)
import LibraryStore
import yl33lyMusicCore
import SwiftUI
import Tokens

struct HistoryEntry {
    let title: String
    let systemImage: String
}

struct PlaybackNavigation<Transport: View>: View {
    let pages: LibraryPageStack
    let session: AppModel.Session
    let layout: MainWindowLayout
    let isSearching: Bool
    let transport: Transport

    var body: some View {
        let metrics = layout.playerMetrics
        let width = metrics.pageTitleWidth
        HStack(spacing: 0) {
            controls
            transport
                .padding(.leading, PlayerToolbarMetrics.groupSpacing)
            Text(isSearching ? String(localized: "Search") : currentTitle)
                .font(.headline)
                .lineLimit(1)
                .padding(.leading, min(width, Spacing.m))
                .frame(width: width, alignment: .leading)
                .clipped()
                .opacity(metrics.pageTitleOpacity)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHidden(metrics.pageTitleOpacity == 0)
        }
        .fixedSize(horizontal: true, vertical: false)
        .animation(nil, value: width)
    }

    private var currentTitle: String {
        pages.location.map { entry($0).title } ?? (session.playlists.selection ?? .music).historyEntry(in: session).title
    }

    private var controls: some View {
        ControlGroup {
            Menu {
                backItems
            } label: {
                Label("Back", systemImage: "chevron.backward")
            } primaryAction: {
                pages.back()
            }
            .symbolContextMenu { backItems }
            .disabled(!pages.canGoBack)
            .modifier(ToolbarHover())
            .help("Back (⌘[)")

            Menu {
                forwardItems
            } label: {
                Label("Forward", systemImage: "chevron.forward")
            } primaryAction: {
                pages.forward()
            }
            .symbolContextMenu { forwardItems }
            .disabled(!pages.canGoForward)
            .modifier(ToolbarHover())
            .help("Forward (⌘])")
        }
        .controlGroupStyle(.navigation)
        .glassEffect(.regular, in: .capsule)
        .menuIndicator(.hidden)
    }

    @ViewBuilder
    private var backItems: some View {
        ForEach(Array(pages.backHistory.enumerated()), id: \.offset) { offset, location in
            Button {
                pages.back(steps: offset + 1)
            } label: {
                label(entry(location))
            }
        }
    }

    @ViewBuilder
    private var forwardItems: some View {
        ForEach(Array(pages.forwardHistory.enumerated()), id: \.offset) { offset, location in
            Button {
                pages.forward(steps: offset + 1)
            } label: {
                label(entry(location))
            }
        }
    }

    private func label(_ entry: HistoryEntry) -> some View {
        Label(entry.title, systemImage: entry.systemImage)
    }

    private func entry(_ location: LibraryLocation) -> HistoryEntry {
        guard let page = location.page else { return location.root.historyEntry(in: session) }
        let content = session.content
        switch page {
        case .album(let id):
            let name = content.albums.first { $0.id == id }?.name
            return HistoryEntry(title: name ?? String(localized: "Album"), systemImage: "square.stack")
        case .artist(let key):
            let name = Discography.artist(key: key, albums: content.albums, tracks: content.tracks)?.name
            return HistoryEntry(title: name ?? String(localized: "Artist"), systemImage: "music.mic")
        case .genre(let name):
            return HistoryEntry(title: name, systemImage: "music.quarternote.3")
        case .dailyMix:
            return HistoryEntry(title: String(localized: "Mix of the Day"), systemImage: "sparkles")
        }
    }
}

extension SidebarItem {
    func historyEntry(in session: AppModel.Session) -> HistoryEntry {
        switch self {
        case .home: HistoryEntry(title: String(localized: "Home"), systemImage: "house")
        case .music: HistoryEntry(title: String(localized: "Songs"), systemImage: "music.note")
        case .artists: HistoryEntry(title: String(localized: "Artists"), systemImage: "music.mic")
        case .albums: HistoryEntry(title: String(localized: "Albums"), systemImage: "square.stack")
        case .compilations: HistoryEntry(title: String(localized: "Compilations"), systemImage: "person.2.crop.square.stack")
        case .genres: HistoryEntry(title: String(localized: "Genres"), systemImage: "music.quarternote.3")
        case .playlists: HistoryEntry(title: String(localized: "Playlists"), systemImage: "music.note.list")
        case .server: HistoryEntry(title: String(localized: "Server"), systemImage: "server.rack")
        case .radio: HistoryEntry(title: String(localized: "Radio"), systemImage: "dot.radiowaves.left.and.right")
        case .smart(let list): HistoryEntry(title: list.title, systemImage: list.systemImage)
        case .playlist(let id):
            HistoryEntry(
                title: session.playlists.all.first { $0.id == id }?.name ?? String(localized: "Playlist"),
                systemImage: "music.note.list"
            )
        case .smartPlaylist(let id):
            HistoryEntry(
                title: session.smartPlaylists.definitions.first { $0.id == id }?.name ?? String(localized: "Playlist"),
                systemImage: SmartPlaylists.systemImage
            )
        }
    }
}
#endif
