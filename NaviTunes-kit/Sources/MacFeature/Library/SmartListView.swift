#if os(macOS)
import LibraryStore
import NaviTunesCore
import SwiftUI

/// The songs of a smart playlist, in the playlist's order: the built-in smart lists and the ones defined
/// on this device.
struct SmartListView: View {
    enum Source {
        case builtIn(SmartList, SmartLists)
        /// `SmartPlaylistDefinition.id`
        case defined(String, SmartPlaylists)
    }

    let source: Source
    let session: AppModel.Session
    let search: String

    init(list: SmartList, lists: SmartLists, session: AppModel.Session, search: String) {
        source = .builtIn(list, lists)
        self.session = session
        self.search = search
    }

    init(smartPlaylist id: String, session: AppModel.Session, search: String) {
        source = .defined(id, session.smartPlaylists)
        self.session = session
        self.search = search
    }

    @State private var sort: TrackSort?

    private var trackIDs: [String] {
        switch source {
        case .builtIn(let list, let lists): lists.trackIDs[list] ?? []
        case .defined(let id, let lists): lists.trackIDs[id] ?? []
        }
    }

    var body: some View {
        NumberedTrackList(trackIDs: trackIDs, session: session, search: search, sort: $sort, editing: nil) {
            switch source {
            case .builtIn(let list, _):
                ContentUnavailableView(list.title, systemImage: list.systemImage, description: Text(list.emptyDescription))
            case .defined(let id, let lists):
                ContentUnavailableView(
                    lists.definition(id)?.name ?? "", systemImage: SmartPlaylists.systemImage,
                    description: Text("No songs match the rules of this smart playlist.")
                )
            }
        }
    }
}
#endif
