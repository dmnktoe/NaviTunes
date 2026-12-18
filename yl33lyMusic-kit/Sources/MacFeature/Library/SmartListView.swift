#if os(macOS)
import LibraryStore
import yl33lyMusicCore
import SwiftUI

struct SmartListView: View {
    enum Source {
        case builtIn(SmartList, SmartLists)
        case defined(String, SmartPlaylists)
    }

    let source: Source
    let session: AppModel.Session

    init(list: SmartList, lists: SmartLists, session: AppModel.Session) {
        source = .builtIn(list, lists)
        self.session = session
    }

    init(smartPlaylist id: String, session: AppModel.Session) {
        source = .defined(id, session.smartPlaylists)
        self.session = session
    }

    @State private var sort: TrackSort?
    @AppStorage(SettingsKey.showPlaylistHeader, store: AppProfile.defaults) private var showsHeader = true

    private var trackIDs: [String] {
        switch source {
        case .builtIn(let list, let lists): lists.trackIDs[list] ?? []
        case .defined(let id, let lists): lists.trackIDs[id] ?? []
        }
    }

    private var title: String {
        switch source {
        case .builtIn(let list, _): list.title
        case .defined(let id, let lists): lists.definition(id)?.name ?? ""
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            PlaylistHeader(
                kicker: String(localized: "Smart Playlist"), title: title, trackIDs: trackIDs, session: session
            )
            .collapsible(isShown: showsHeader, height: PlaylistHeader.height)
            list
        }
        .environment(\.offersPlaylistHeader, true)
        .animation(CollapsibleHeader.motion, value: showsHeader)
    }

    private var list: some View {
        NumberedTrackList(trackIDs: trackIDs, session: session, sort: $sort, editing: nil) {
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

