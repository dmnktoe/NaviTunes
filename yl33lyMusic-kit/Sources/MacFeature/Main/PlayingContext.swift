#if os(macOS)
import LibraryStore
import yl33lyMusicCore
import SwiftUI

struct PlayingContext: Equatable {
    let item: SidebarItem
    let title: String
    let systemImage: String

    static func current(in session: AppModel.Session, smartLists: SmartLists) -> PlayingContext? {
        let playback = session.playback
        let count = playback.sourceCount
        guard count > 0 else { return nil }
        for playlist in session.playlists.all where playlist.trackIDs.count >= count {
            let ids = session.content.rows(for: playlist.trackIDs).map(\.id)
            if playback.isPlaying(fromAnyOrderOf: ids) {
                return PlayingContext(item: .playlist(playlist.id), title: playlist.name, systemImage: "music.note.list")
            }
        }
        for definition in session.smartPlaylists.definitions {
            if playback.isPlaying(fromAnyOrderOf: session.smartPlaylists.trackIDs[definition.id] ?? []) {
                return PlayingContext(item: .smartPlaylist(definition.id), title: definition.name, systemImage: SmartPlaylists.systemImage)
            }
        }
        for list in SmartList.allCases where playback.isPlaying(fromAnyOrderOf: smartLists.trackIDs[list] ?? []) {
            return PlayingContext(item: .smart(list), title: list.title, systemImage: list.systemImage)
        }
        return nil
    }

    static func open(in session: AppModel.Session, smartLists: SmartLists, pages: LibraryPageStack? = nil) {
        if let context = current(in: session, smartLists: smartLists) {
            if let pages {
                pages.visit(context.item)
            } else if session.playlists.selection == context.item {
                WindowState.shared.rootRequests += 1
            } else {
                session.playlists.selection = context.item
            }
        } else if let albumID = session.playback.track?.albumID {
            if let pages {
                pages.open(.album(albumID))
            } else {
                WindowState.shared.requestedPage = .album(albumID)
            }
        }
    }
}
#endif
