#if os(macOS)
import LibraryStore
import yl33lyMusicCore
import SwiftUI

struct HistoryEntry {
    let title: String
    let systemImage: String

    static let search = HistoryEntry(title: String(localized: "Search"), systemImage: "magnifyingglass")
}

struct HistoryButtons: View {
    let pages: LibraryPageStack
    let session: AppModel.Session
    let root: HistoryEntry

    var body: some View {
        ControlGroup {
            Menu {
                backItems
            } label: {
                Label("Back", systemImage: "chevron.backward")
            } primaryAction: {
                pages.back()
            }
            .contextMenu { backItems }
            .disabled(!pages.canGoBack)
            .help("Back (⌘[)")

            Menu {
                forwardItems
            } label: {
                Label("Forward", systemImage: "chevron.forward")
            } primaryAction: {
                pages.forward()
            }
            .contextMenu { forwardItems }
            .disabled(!pages.canGoForward)
            .help("Forward (⌘])")
        }
        .controlGroupStyle(.navigation)
        .menuIndicator(.hidden)
    }

    @ViewBuilder
    private var backItems: some View {
        ForEach(Array(pages.backHistory.enumerated()), id: \.offset) { offset, page in
            Button {
                pages.back(steps: offset + 1)
            } label: {
                label(entry(page))
            }
        }
        if pages.canGoBack {
            Button {
                pages.back(steps: pages.depth)
            } label: {
                label(root)
            }
        }
    }

    @ViewBuilder
    private var forwardItems: some View {
        ForEach(Array(pages.forwardHistory.enumerated()), id: \.offset) { offset, page in
            Button {
                pages.forward(steps: offset + 1)
            } label: {
                label(entry(page))
            }
        }
    }

    private func label(_ entry: HistoryEntry) -> some View {
        Label(entry.title, systemImage: entry.systemImage)
    }

    private func entry(_ page: LibraryPage) -> HistoryEntry {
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
