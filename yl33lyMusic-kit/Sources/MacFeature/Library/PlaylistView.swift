#if os(macOS)
import LibraryStore
import yl33lyMusicCore
import SwiftData
import SwiftUI

struct PlaylistView: View {
    let playlistID: String
    let session: AppModel.Session

    @Query private var playlists: [LibraryPlaylist]
    @State private var sort: TrackSort?
    @AppStorage(SettingsKey.showPlaylistHeader, store: AppProfile.defaults) private var showsHeader = true
    @Environment(\.undoManager) private var undoManager

    init(playlistID: String, session: AppModel.Session) {
        self.playlistID = playlistID
        self.session = session
        _playlists = Query(filter: #Predicate<LibraryPlaylist> { $0.id == playlistID })
        _sort = State(initialValue: Self.storedSort(for: playlistID))
    }

    private var model: PlaylistsModel { session.playlists }

    private var trackIDs: [String] {
        model.pendingTracks[playlistID] ?? playlists.first?.trackIDs ?? []
    }

    private var canEdit: Bool { playlists.first.map { !$0.isReadOnly } ?? false }

    var body: some View {
        VStack(spacing: 0) {
            PlaylistHeader(
                kicker: String(localized: "Playlist"), title: playlists.first?.name ?? "",
                trackIDs: trackIDs, session: session
            )
            .collapsible(isShown: showsHeader, height: PlaylistHeader.height)
            list
        }
        .environment(\.offersPlaylistHeader, true)
        .animation(CollapsibleHeader.motion, value: showsHeader)
    }

    private var list: some View {
        NumberedTrackList(
            trackIDs: trackIDs, session: session, sort: $sort,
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

