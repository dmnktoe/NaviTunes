#if os(macOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import SwiftUI

/// Moving and removing songs of a numbered list. Positions count in the whole list (`trackIDs`), from 0,
/// so songs the library doesn't know right now keep their place.
struct TrackOrderEditing {
    /// Moves the songs at `positions` before the song at `destination` (`trackIDs.count` for the end).
    var move: (_ positions: [Int], _ destination: Int) -> Void
    var remove: (_ positions: [Int]) -> Void
}

/// A list of songs in an order of its own, numbered in that order: a playlist or a smart playlist.
/// The same table as the song list; searching and sorting by a column keep the numbers.
struct NumberedTrackList<Empty: View>: View {
    let trackIDs: [String]
    let session: AppModel.Session
    let search: String
    @Binding var sort: TrackSort?
    /// `nil` for a list that can't be changed.
    let editing: TrackOrderEditing?
    /// Shown when the list has no songs at all (not when a search finds none).
    let empty: Empty

    init(
        trackIDs: [String], session: AppModel.Session, search: String, sort: Binding<TrackSort?>,
        editing: TrackOrderEditing?, @ViewBuilder empty: () -> Empty
    ) {
        self.trackIDs = trackIDs
        self.session = session
        self.search = search
        _sort = sort
        self.editing = editing
        self.empty = empty()
    }

    @State private var arranged = Arranged()
    @State private var selection = Set<String>()
    @Environment(\.undoManager) private var undoManager

    /// A place in the list.
    struct Entry {
        /// Unique in the list, even if the same song appears more than once.
        var key: String
        /// Position in `trackIDs`.
        var index: Int
        var row: TrackRow
    }

    struct Arranged {
        var entries: [Entry] = []
        var rows: [TrackRow] = []
        var keys: [String] = []
        var numbers: [Int] = []
        /// Number of songs before searching.
        var total = 0
        var duration = 0
        var size = 0
        var isReady = false
        var generation = 0
        var layout = 0
    }

    /// Everything the shown rows depend on.
    private struct Inputs: Equatable {
        var trackIDs: [String]
        var revision: Int
        var isLoaded: Bool
        var search: String
        var sort: TrackSort?
    }

    private var content: LibraryContent { session.content }
    private var playback: Playback { session.playback }
    private var canReorder: Bool { editing != nil && sort == nil && TrackFilter(search: search).isEmpty }

    var body: some View {
        let inputs = Inputs(
            trackIDs: trackIDs, revision: content.revision, isLoaded: content.isLoaded, search: search, sort: sort
        )
        Group {
            if arranged.isReady, arranged.rows.isEmpty {
                if arranged.total > 0 {
                    ContentUnavailableView.search(text: search)
                } else {
                    empty
                }
            } else {
                TrackTable(
                    rows: arranged.rows, generation: arranged.generation, layout: arranged.layout,
                    selection: $selection, sort: $sort, content: content, playlists: session.playlists, onReveal: reveal,
                    onRate: { content.setRating($0, for: targets(clicked: $1), undoManager: undoManager) },
                    onStar: { content.setStarred($0, for: targets(clicked: $1), undoManager: undoManager) },
                    nowPlaying: playback.track.map { NowPlayingMark(id: $0.id, isPlaying: playback.isPlaying) },
                    actions: actions,
                    playlist: TrackTable.PlaylistEditing(
                        keys: arranged.keys, numbers: arranged.numbers, canEdit: editing != nil, canReorder: canReorder,
                        move: { move($0, to: $1) }, remove: { remove($0) }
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
            ids: Set(selectedEntries.map(\.row.id)), ordered: { selectedEntries.map(\.row.id) }, content: content,
            playlists: session.playlists, reveal: reveal, playback: playback, play: { playSelection() },
            move: canReorder && !selection.isEmpty ? { moveSelection(by: $0) } : nil,
            downloads: session.downloads
        ))
    }

    // MARK: - Rows

    private func arrange(_ inputs: Inputs, layoutChanged: Bool) {
        guard inputs.isLoaded else { return }
        var seen: [String: Int] = [:]
        var entries: [Entry] = []
        entries.reserveCapacity(inputs.trackIDs.count)
        // Songs no longer in the library drop out; the numbers stay those of the list.
        for (index, id) in inputs.trackIDs.enumerated() {
            guard let row = content.row(for: id) else { continue }
            let occurrence = seen[id, default: 0]
            seen[id] = occurrence + 1
            entries.append(Entry(key: occurrence == 0 ? id : "\(id)#\(occurrence)", index: index, row: row))
        }
        let total = entries.count

        let filter = TrackFilter(search: inputs.search)
        if !filter.isEmpty {
            let matching = Set(filter.apply(to: entries.map(\.row)).map(\.id))
            entries = entries.filter { matching.contains($0.row.id) }
        }
        if let sort = inputs.sort {
            // Equal songs keep the list's order among themselves.
            entries.sort {
                let order = sort.compare($0.row, $1.row)
                return order == .orderedSame ? $0.index < $1.index : order == .orderedAscending
            }
        }

        var next = Arranged()
        next.entries = entries
        next.rows = entries.map(\.row)
        next.keys = entries.map(\.key)
        next.numbers = entries.map { $0.index + 1 }
        next.total = total
        next.duration = entries.reduce(0) { $0 + $1.row.duration }
        next.size = entries.reduce(0) { $0 + $1.row.size }
        next.isReady = true
        next.generation = arranged.generation + 1
        next.layout = arranged.layout + (layoutChanged ? 1 : 0)
        arranged = next
        selection.formIntersection(next.keys)
        registerStartList()
    }

    private var selectedEntries: [Entry] {
        selection.isEmpty ? [] : arranged.entries.filter { selection.contains($0.key) }
    }

    /// A click on the stars in a selected row applies to the whole selection, otherwise only to this song.
    private func targets(clicked id: String) -> [String] {
        let selected = selectedEntries.map(\.row.id)
        return selected.count > 1 && selected.contains(id) ? Array(Set(selected)) : [id]
    }

    // MARK: - Playback

    private var actions: TrackTable.Actions {
        TrackTable.Actions(
            play: { row in playback.play(trackIDs: arranged.rows.map(\.id), startAt: row) },
            playOnly: { playback.play(trackIDs: $0, startAt: 0) },
            playNext: { playback.playNext($0) },
            enqueue: { playback.enqueue($0) },
            togglePlayPause: { playback.togglePlayPause() }
        )
    }

    /// “Play” from the menu: one selected song starts the list from there, several play only themselves.
    private func playSelection() {
        let selected = selectedEntries
        if selected.count == 1, let row = arranged.entries.firstIndex(where: { $0.key == selected[0].key }) {
            playback.play(trackIDs: arranged.rows.map(\.id), startAt: row)
        } else {
            playback.play(trackIDs: selected.map(\.row.id), startAt: 0)
        }
    }

    /// While nothing is playing, Play starts this list, at the selected song or from the top.
    private func registerStartList() {
        guard arranged.isReady else { return }
        let ids = arranged.rows.map(\.id)
        let start = selection.isEmpty ? nil : arranged.keys.firstIndex { selection.contains($0) }
        playback.startList = { (ids, start) }
    }

    private func reveal(_ selection: BrowserSelection) {
        session.playlists.reveal = selection
        session.playlists.selection = .music
    }

    // MARK: - Editing

    /// Moves rows before the target row, as positions in the whole list.
    private func move(_ rows: IndexSet, to target: Int) {
        guard let editing else { return }
        let entries = arranged.entries
        let moving = rows.filter { $0 < entries.count }.map { entries[$0].index }
        let destination = target < entries.count ? entries[target].index : trackIDs.count
        editing.move(moving, destination)
    }

    /// Moves the selection one place up (−1) or down (+1): reordering without the mouse.
    private func moveSelection(by step: Int) {
        let rows = IndexSet(arranged.keys.indices.filter { selection.contains(arranged.keys[$0]) })
        guard let first = rows.first, let last = rows.last else { return }
        if step < 0, first > 0 {
            move(rows, to: first - 1)
        } else if step > 0, last + 1 < arranged.keys.count {
            move(rows, to: last + 2)
        }
    }

    private func remove(_ rows: IndexSet) {
        guard let editing else { return }
        let entries = arranged.entries
        let removing = rows.filter { $0 < entries.count }.map { entries[$0].index }
        selection = []
        editing.remove(removing)
    }

    // MARK: - Status line

    private var status: String {
        guard arranged.isReady else { return "" }
        let selected = selectedEntries
        if selected.count > 1 {
            let count = selected.count.formatted()
            let total = arranged.rows.count.formatted()
            return String(localized: "\(count) of \(total) songs selected") + ", "
                + Formats.totalDuration(seconds: selected.reduce(0) { $0 + $1.row.duration }) + ", "
                + Formats.size(bytes: selected.reduce(0) { $0 + $1.row.size })
        }
        return Formats.summary(tracks: arranged.rows.count, seconds: arranged.duration, bytes: arranged.size)
    }
}
#endif
