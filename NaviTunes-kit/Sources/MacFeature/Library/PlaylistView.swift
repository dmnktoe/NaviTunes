#if os(macOS)
import LibraryStore
import NaviTunesCore
import SwiftData
import SwiftUI

/// The songs of a playlist, with reordering by dragging and removing where the playlist allows it.
/// Remembers a sort order per playlist.
struct PlaylistView: View {
    let playlistID: String
    let session: AppModel.Session
    let search: String

    @Query private var playlists: [LibraryPlaylist]
    @State private var sort: TrackSort?
    @Environment(\.undoManager) private var undoManager

    init(playlistID: String, session: AppModel.Session, search: String) {
        self.playlistID = playlistID
        self.session = session
        self.search = search
        _playlists = Query(filter: #Predicate<LibraryPlaylist> { $0.id == playlistID })
        _sort = State(initialValue: Self.storedSort(for: playlistID))
    }

    private var model: PlaylistsModel { session.playlists }

    /// The current contents: a change just made takes precedence over the state of the mirror.
    private var trackIDs: [String] {
        model.pendingTracks[playlistID] ?? playlists.first?.trackIDs ?? []
    }

    private var canEdit: Bool { playlists.first.map { !$0.isReadOnly } ?? false }

    var body: some View {
        NumberedTrackList(
            trackIDs: trackIDs, session: session, search: search, sort: $sort,
            editing: canEdit ? TrackOrderEditing(move: { move($0, before: $1) }, remove: { remove($0) }) : nil
        ) {
            ContentUnavailableView(
                "Empty Playlist", systemImage: "music.note.list",
                description: Text(canEdit
                    ? String(localized: "Drag songs from the library onto the playlist, or choose “Add to Playlist”.")
                    : String(localized: "This playlist is managed by the server."))
            )
        }
        .onChange(of: sort) { _, new in Self.store(new, for: playlistID) }
    }

    // MARK: - Editing

    /// The work is done on the server's whole playlist, so that songs this library does not know right
    /// now stay in it.
    private func move(_ positions: [Int], before destination: Int) {
        model.setTracks(
            PlaylistOrder.moving(positions, before: destination, in: trackIDs), for: playlistID, undoManager: undoManager
        )
    }

    private func remove(_ positions: [Int]) {
        model.setTracks(PlaylistOrder.removing(positions, from: trackIDs), for: playlistID, undoManager: undoManager)
    }

    // MARK: - Remembering the sort order

    private static func storedSort(for id: String) -> TrackSort? {
        guard let stored = (AppProfile.defaults.dictionary(forKey: SettingsKey.playlistSort) as? [String: String])?[id] else { return nil }
        let descending = stored.hasPrefix("-")
        return TrackSortField(rawValue: descending ? String(stored.dropFirst()) : stored)
            .map { TrackSort($0, order: descending ? .reverse : .forward) }
    }

    private static func store(_ sort: TrackSort?, for id: String) {
        var all = AppProfile.defaults.dictionary(forKey: SettingsKey.playlistSort) as? [String: String] ?? [:]
        all[id] = sort.map { ($0.order == .reverse ? "-" : "") + $0.field.rawValue }
        AppProfile.defaults.set(all, forKey: SettingsKey.playlistSort)
    }
}
#endif
