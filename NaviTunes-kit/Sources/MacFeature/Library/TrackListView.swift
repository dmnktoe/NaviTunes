#if os(macOS)
import DesignSystem
import LibraryStore
import NaviTunesCore
import OSLog
import SwiftUI

/// The song list: computes filter and sort order in the background and shows the result in the table.
struct TrackListView: View {
    let content: LibraryContent
    let playback: Playback
    let playlists: PlaylistsModel
    let filter: TrackFilter
    /// “Show Album” and “Show Artist” from the context menu.
    let onReveal: (BrowserSelection) -> Void
    /// Set for the album list: an album's cover stands to the left of its songs.
    var covers: CoverArtCache?

    @Environment(AppModel.self) private var app
    @Environment(\.undoManager) private var undoManager

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Library")

    @State private var arranged = Arranged()
    @State private var selection = Set<TrackRow.ID>()
    @State private var selectionTotals: (count: Int, duration: Int, size: Int)?

    // The sort order lives in the settings so that the View menu sees and changes the same one.
    @AppStorage(SettingsKey.trackSortField, store: AppProfile.defaults) private var sortField = TrackSortField.albumArtist
    @AppStorage(SettingsKey.trackSortAscending, store: AppProfile.defaults) private var sortAscending = true

    /// Everything the shown rows depend on.
    private struct Query: Hashable {
        var revision: Int
        var filter: TrackFilter
        var sort: TrackSort
    }

    struct Arranged: Sendable {
        var rows: [TrackRow] = []
        var duration = 0
        var size = 0
        /// `false` until the first computation.
        var isReady = false
        /// Increments with every change to `rows`.
        var generation = 0
        /// Increments when the filter or sort order changed.
        var layout = 0
        var filter = TrackFilter()
        var sort = TrackSort(.albumArtist)
    }

    private var sort: TrackSort { TrackSort(sortField, order: sortAscending ? .forward : .reverse) }

    private var sortBinding: Binding<TrackSort?> {
        Binding(get: { sort }, set: { new in
            guard let new else { return }
            sortField = new.field
            sortAscending = new.order == .forward
        })
    }

    var body: some View {
        Group {
            if !content.isLoaded || (arranged.isReady && arranged.rows.isEmpty) {
                LibraryEmptyState(search: filter.search, isFiltered: !filter.isEmpty)
            } else {
                TrackTable(
                    rows: arranged.rows, generation: arranged.generation, layout: arranged.layout,
                    selection: $selection, sort: sortBinding, content: content, playlists: playlists, onReveal: onReveal,
                    onRate: { rate($0, clicked: $1) }, onStar: { star($0, clicked: $1) },
                    nowPlaying: playback.track.map { NowPlayingMark(id: $0.id, isPlaying: playback.isPlaying) },
                    actions: actions, artwork: covers.map { TrackTable.Artwork(covers: $0) },
                    downloads: app.session?.downloads
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StatusBar(text: status, tools: covers == nil ? .tracks : .albumList)
        }
        // Sorting and filtering run in the background; an outdated result is discarded.
        .task(id: Query(revision: content.revision, filter: filter, sort: sort)) {
            guard content.isLoaded else { return }
            let clock = ContinuousClock()
            let started = clock.now
            var result = await Self.arrange(content.tracks, filter: filter, sort: sort)
            guard !Task.isCancelled else { return }
            result.generation = arranged.generation + 1
            let sameLayout = arranged.isReady && arranged.filter == filter && arranged.sort == sort
            result.layout = arranged.layout + (sameLayout ? 0 : 1)
            arranged = result
            let elapsed = clock.now - started
            let milliseconds = Int(elapsed.components.seconds) * 1000 + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
            Self.log.info("Song list: \(result.rows.count) of \(content.tracks.count) rows in \(milliseconds) ms")
            updateSelectionTotals()
            registerStartList()
        }
        .focusedSceneValue(\.trackMenu, TrackMenuContext(
            ids: selection, ordered: { orderedSelection(selection) }, content: content, playlists: playlists,
            reveal: onReveal, playback: playback, play: { playSelection() }, downloads: app.session?.downloads
        ))
        .onChange(of: selection) {
            updateSelectionTotals()
            registerStartList()
        }
        .onAppear { registerStartList() }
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
        let ids = orderedSelection(selection)
        if ids.count == 1, let row = arranged.rows.firstIndex(where: { $0.id == ids[0] }) {
            playback.play(trackIDs: arranged.rows.map(\.id), startAt: row)
        } else {
            playback.play(trackIDs: ids, startAt: 0)
        }
    }

    /// While nothing is playing, Play starts this list, at the selected song or from the top.
    private func registerStartList() {
        guard arranged.isReady else { return }
        let rows = arranged.rows
        let selection = selection
        playback.startList = {
            (rows.map(\.id), selection.isEmpty ? nil : rows.firstIndex { selection.contains($0.id) })
        }
    }

    @concurrent
    private nonisolated static func arrange(_ tracks: [TrackRow], filter: TrackFilter, sort: TrackSort) async -> Arranged {
        let rows = filter.apply(to: tracks).sorted(using: sort)
        var duration = 0
        var size = 0
        for row in rows {
            duration += row.duration
            size += row.size
        }
        return Arranged(rows: rows, duration: duration, size: size, isReady: true, filter: filter, sort: sort)
    }

    // MARK: - Rating

    /// The selection in list order (a set has none).
    private func orderedSelection(_ ids: Set<TrackRow.ID>) -> [String] {
        ids.count <= 1 ? Array(ids) : arranged.rows.lazy.map(\.id).filter(ids.contains)
    }

    /// A click on the stars in a selected row applies to the whole selection, otherwise only to this row.
    private func targets(clicked id: String) -> [String] {
        selection.contains(id) && selection.count > 1 ? orderedSelection(selection) : [id]
    }

    private func rate(_ rating: Int, clicked id: String) {
        let ids = targets(clicked: id)
        patch(ids) { $0.rating = rating }
        content.setRating(rating, for: ids, undoManager: undoManager)
    }

    private func star(_ starred: Bool, clicked id: String) {
        let ids = targets(clicked: id)
        patch(ids) { $0.isStarred = starred }
        content.setStarred(starred, for: ids, undoManager: undoManager)
    }

    /// Shows the change at once; the recomputed list follows a moment later.
    private func patch(_ ids: [String], _ change: (inout TrackRow) -> Void) {
        let ids = Set(ids)
        for index in arranged.rows.indices where ids.contains(arranged.rows[index].id) {
            change(&arranged.rows[index])
        }
        arranged.generation += 1
    }

    // MARK: - Status line

    private func updateSelectionTotals() {
        guard selection.count > 1 else {
            selectionTotals = nil
            return
        }
        var totals = (count: 0, duration: 0, size: 0)
        for row in arranged.rows where selection.contains(row.id) {
            totals.count += 1
            totals.duration += row.duration
            totals.size += row.size
        }
        selectionTotals = totals.count > 1 ? totals : nil
    }

    private var status: String {
        guard arranged.isReady else { return "" }
        if let selectionTotals {
            let count = selectionTotals.count.formatted()
            let total = arranged.rows.count.formatted()
            return String(localized: "\(count) of \(total) songs selected") + ", "
                + Formats.totalDuration(seconds: selectionTotals.duration) + ", " + Formats.size(bytes: selectionTotals.size)
        }
        return Formats.summary(tracks: arranged.rows.count, seconds: arranged.duration, bytes: arranged.size)
    }
}
#endif
