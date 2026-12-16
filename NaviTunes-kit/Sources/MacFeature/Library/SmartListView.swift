#if os(macOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI

/// The songs of a smart playlist: the same table as the song list, in the playlist's order.
/// Shows the built-in smart lists and the ones defined on this device.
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

    @State private var arranged = Arranged()
    @State private var selection = Set<String>()
    @State private var sort: TrackSort?
    @Environment(\.undoManager) private var undoManager

    struct Arranged {
        var rows: [TrackRow] = []
        var numbers: [Int] = []
        var total = 0
        var duration = 0
        var size = 0
        var isReady = false
        var generation = 0
        var layout = 0
    }

    private struct Inputs: Equatable {
        var trackIDs: [String]
        var revision: Int
        var search: String
        var sort: TrackSort?
    }

    private var content: LibraryContent { session.content }
    private var playback: Playback { session.playback }

    private var trackIDs: [String] {
        switch source {
        case .builtIn(let list, let lists): lists.trackIDs[list] ?? []
        case .defined(let id, let lists): lists.trackIDs[id] ?? []
        }
    }

    @ViewBuilder
    private var emptyList: some View {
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

    var body: some View {
        let inputs = Inputs(trackIDs: trackIDs, revision: content.revision, search: search, sort: sort)
        Group {
            if arranged.isReady, arranged.rows.isEmpty {
                if arranged.total > 0 {
                    ContentUnavailableView.search(text: search)
                } else {
                    emptyList
                }
            } else {
                TrackTable(
                    rows: arranged.rows, generation: arranged.generation, layout: arranged.layout,
                    selection: $selection, sort: $sort, content: content, playlists: session.playlists, onReveal: reveal,
                    onRate: { content.setRating($0, for: targets(clicked: $1), undoManager: undoManager) },
                    onStar: { content.setStarred($0, for: targets(clicked: $1), undoManager: undoManager) },
                    nowPlaying: playback.track.map { NowPlayingMark(id: $0.id, isPlaying: playback.isPlaying) },
                    actions: TrackTable.Actions(
                        play: { row in playback.play(trackIDs: arranged.rows.map(\.id), startAt: row) },
                        playOnly: { playback.play(trackIDs: $0, startAt: 0) },
                        playNext: { playback.playNext($0) },
                        enqueue: { playback.enqueue($0) },
                        togglePlayPause: { playback.togglePlayPause() }
                    ),
                    // Only for the number column; the playlist cannot be edited.
                    playlist: TrackTable.PlaylistEditing(
                        keys: arranged.rows.map(\.id), numbers: arranged.numbers, canEdit: false, canReorder: false,
                        move: { _, _ in }, remove: { _ in }
                    ),
                    downloads: session.downloads
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StatusBar(text: status, tools: .tracks)
        }
        .onChange(of: inputs, initial: true) { old, new in
            arrange(new, layoutChanged: old.search != new.search || old.sort != new.sort)
        }
        .onChange(of: selection) { registerStartList() }
        .focusedSceneValue(\.trackMenu, TrackMenuContext(
            ids: selection, ordered: { arranged.rows.map(\.id).filter { selection.contains($0) } }, content: content,
            playlists: session.playlists, reveal: reveal, playback: playback, play: { playSelection() }, move: nil,
            downloads: session.downloads
        ))
    }

    private func arrange(_ inputs: Inputs, layoutChanged: Bool) {
        guard content.isLoaded else { return }
        var entries = inputs.trackIDs.enumerated().compactMap { index, id in content.row(for: id).map { (index, $0) } }
        let total = entries.count
        let filter = TrackFilter(search: inputs.search)
        if !filter.isEmpty {
            let matching = Set(filter.apply(to: entries.map(\.1)).map(\.id))
            entries = entries.filter { matching.contains($0.1.id) }
        }
        if let sort = inputs.sort {
            entries.sort {
                let order = sort.compare($0.1, $1.1)
                return order == .orderedSame ? $0.0 < $1.0 : order == .orderedAscending
            }
        }
        var next = Arranged()
        next.rows = entries.map(\.1)
        next.numbers = entries.map { $0.0 + 1 }
        next.total = total
        next.duration = next.rows.reduce(0) { $0 + $1.duration }
        next.size = next.rows.reduce(0) { $0 + $1.size }
        next.isReady = true
        next.generation = arranged.generation + 1
        next.layout = arranged.layout + (layoutChanged ? 1 : 0)
        arranged = next
        selection.formIntersection(next.rows.map(\.id))
        registerStartList()
    }

    private func targets(clicked id: String) -> [String] {
        selection.count > 1 && selection.contains(id) ? Array(selection) : [id]
    }

    private func playSelection() {
        let ids = arranged.rows.map(\.id)
        if selection.count == 1, let row = ids.firstIndex(where: { selection.contains($0) }) {
            playback.play(trackIDs: ids, startAt: row)
        } else {
            playback.play(trackIDs: ids.filter { selection.contains($0) }, startAt: 0)
        }
    }

    /// While nothing is playing, Play starts this list, at the selected song or from the top.
    private func registerStartList() {
        guard arranged.isReady else { return }
        let ids = arranged.rows.map(\.id)
        let start = selection.isEmpty ? nil : ids.firstIndex { selection.contains($0) }
        playback.startList = { (ids, start) }
    }

    private func reveal(_ selection: BrowserSelection) {
        session.playlists.reveal = selection
        session.playlists.selection = .music
    }

    private var status: String {
        guard arranged.isReady else { return "" }
        return Formats.summary(tracks: arranged.rows.count, seconds: arranged.duration, bytes: arranged.size)
    }
}
#endif
