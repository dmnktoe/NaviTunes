#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import SwiftUI

struct TrackOrderEditing {
    var move: (_ positions: [Int], _ destination: Int) -> Void
    var remove: (_ positions: [Int]) -> Void
}

struct NumberedTrackList<Empty: View>: View {
    let trackIDs: [String]
    let session: AppModel.Session
    @Binding var sort: TrackSort?
    let editing: TrackOrderEditing?
    let empty: Empty

    init(
        trackIDs: [String], session: AppModel.Session, sort: Binding<TrackSort?>,
        editing: TrackOrderEditing?, @ViewBuilder empty: () -> Empty
    ) {
        self.trackIDs = trackIDs
        self.session = session
        _sort = sort
        self.editing = editing
        self.empty = empty()
    }

    @AppStorage(SettingsKey.playlistCompactList, store: AppProfile.defaults) private var playlistCompactList = false
    @State private var arranged = Arranged()
    @State private var selection = Set<String>()
    @State private var search = ""
    @State private var positionAscending = true
    @State private var pendingReorder: ReorderSelection?
    @Environment(\.undoManager) private var undoManager

    struct Entry {
        var key: String
        var index: Int
        var row: TrackRow
    }

    struct Arranged {
        var entries: [Entry] = []
        var rows: [TrackRow] = []
        var keys: [String] = []
        var numbers: [Int] = []
        var total = 0
        var duration = 0
        var size = 0
        var isReady = false
        var generation = 0
        var layout = 0
    }

    private struct ReorderSelection {
        let trackIDs: [String]
        let indexes: Set<Int>
    }

    private struct Inputs: Equatable {
        var trackIDs: [String]
        var revision: Int
        var isLoaded: Bool
        var search: String
        var sort: TrackSort?
        var positionAscending: Bool
    }

    private var content: LibraryContent { session.content }
    private var playback: Playback { session.playback }
    private var canReorder: Bool { editing != nil && sort == nil && positionAscending && TrackFilter(search: search).isEmpty }

    var body: some View {
        let inputs = Inputs(
            trackIDs: trackIDs, revision: content.revision, isLoaded: content.isLoaded, search: search, sort: sort,
            positionAscending: positionAscending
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
                        keys: arranged.keys, numbers: arranged.numbers, positionAscending: $positionAscending,
                        canEdit: editing != nil, canReorder: canReorder,
                        move: { move($0, to: $1) }, remove: { remove($0) }
                    ),
                    downloads: session.downloads, compactCovers: playlistCompactList ? session.covers : nil,
                    compactColumnsRevision: ViewOptionsPresenter.shared.columnsRevision
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StatusBar(text: status, tools: .tracks, filter: $search)
        }
        .onChange(of: inputs, initial: true) { old, new in
            arrange(new, layoutChanged: old.search != new.search || old.sort != new.sort || old.positionAscending != new.positionAscending)
        }
        .onChange(of: trackIDs) { _, ids in
            if let pendingReorder, pendingReorder.trackIDs != ids { self.pendingReorder = nil }
        }
        .onChange(of: selection) { registerStartList() }
        .trackMenuContext(TrackMenuContext(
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
            entries.sort {
                let order = sort.compare($0.row, $1.row)
                return order == .orderedSame ? $0.index < $1.index : order == .orderedAscending
            }
        } else if !inputs.positionAscending {
            entries.reverse()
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
        if let pendingReorder, inputs.trackIDs == pendingReorder.trackIDs {
            selection = Set(next.entries.filter { pendingReorder.indexes.contains($0.index) }.map(\.key))
            self.pendingReorder = nil
        } else {
            selection.formIntersection(next.keys)
        }
        registerStartList()
    }

    private var selectedEntries: [Entry] {
        selection.isEmpty ? [] : arranged.entries.filter { selection.contains($0.key) }
    }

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

    private func playSelection() {
        let selected = selectedEntries
        if selected.count == 1, let row = arranged.entries.firstIndex(where: { $0.key == selected[0].key }) {
            playback.play(trackIDs: arranged.rows.map(\.id), startAt: row)
        } else {
            playback.play(trackIDs: selected.map(\.row.id), startAt: 0)
        }
    }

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

    private func move(_ rows: IndexSet, to target: Int) {
        guard let editing, canReorder, target >= 0 else { return }
        let entries = arranged.entries
        let moving = rows.filter { entries.indices.contains($0) }.map { entries[$0].index }
        guard !moving.isEmpty else { return }
        let destination = target < entries.count ? entries[target].index : trackIDs.count
        let original = Array(trackIDs.indices)
        let order = PlaylistOrder.applyingMove(moving, before: destination, in: original)
        let reordered = order.map { trackIDs[$0] }
        guard reordered != trackIDs else { return }
        let selected = Set(selectedEntries.map(\.index))
        pendingReorder = ReorderSelection(
            trackIDs: reordered, indexes: Set(order.indices.filter { selected.contains(order[$0]) })
        )
        editing.move(moving, destination)
    }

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

