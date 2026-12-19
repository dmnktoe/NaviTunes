#if os(macOS)
import DesignSystem
import LibraryStore
import yl33lyMusicCore
import OSLog
import SwiftUI

struct TrackListView: View {
    let content: LibraryContent
    let playback: Playback
    let playlists: PlaylistsModel
    let filter: TrackFilter
    let onReveal: (BrowserSelection) -> Void
    var covers: CoverArtCache?
    private var displaySettings: TrackDisplaySettings

    @Environment(AppModel.self) private var app
    @Environment(\.undoManager) private var undoManager

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Library")

    @State private var arranged = Arranged()
    @State private var selection = Set<TrackRow.ID>()
    @State private var selectionTotals: (count: Int, duration: Int, size: Int)?
    @State private var filterText = ""

    @AppStorage private var sortField: TrackSortField
    @AppStorage private var sortAscending: Bool

    init(
        content: LibraryContent, playback: Playback, playlists: PlaylistsModel, filter: TrackFilter,
        section: BrowseSection? = nil, onReveal: @escaping (BrowserSelection) -> Void, covers: CoverArtCache? = nil
    ) {
        self.content = content
        self.playback = playback
        self.playlists = playlists
        self.filter = filter
        self.onReveal = onReveal
        self.covers = covers
        displaySettings = TrackDisplaySettings(section: section?.albumDisplaySection)
        _sortField = AppStorage(wrappedValue: .albumArtist, section?.sortFieldKey ?? SettingsKey.trackSortField)
        _sortAscending = AppStorage(wrappedValue: true, section?.sortAscendingKey ?? SettingsKey.trackSortAscending)
    }

    private struct Query: Hashable {
        var revision: Int
        var filter: TrackFilter
        var sort: TrackSort
    }

    struct Arranged: Sendable {
        var rows: [TrackRow] = []
        var duration = 0
        var size = 0
        var isReady = false
        var generation = 0
        var layout = 0
        var filter = TrackFilter()
        var sort = TrackSort(.albumArtist)
    }

    private static var recent: [Query: Arranged] = [:]
    private static let recentLimit = 4

    private var sort: TrackSort { TrackSort(sortField, order: sortAscending ? .forward : .reverse) }

    private var shownFilter: TrackFilter {
        var shown = filter
        shown.search = filterText
        return shown
    }

    private var query: Query { Query(revision: content.revision, filter: shownFilter, sort: sort) }

    private var shown: Arranged {
        arranged.isReady ? arranged : Self.recent[query] ?? arranged
    }

    private var sortBinding: Binding<TrackSort?> {
        Binding(get: { sort }, set: { new in
            guard let new else { return }
            sortField = new.field
            sortAscending = new.order == .forward
        })
    }

    var body: some View {
        let shown = shown
        Group {
            if !content.isLoaded || (shown.isReady && shown.rows.isEmpty) {
                LibraryEmptyState(search: filterText, isFiltered: !filter.isEmpty)
            } else {
                TrackTable(
                    rows: shown.rows, generation: shown.generation, layout: shown.layout,
                    selection: $selection, sort: sortBinding, content: content, playlists: playlists, onReveal: onReveal,
                    onRate: { rate($0, clicked: $1) }, onStar: { star($0, clicked: $1) },
                    nowPlaying: playback.track.map { NowPlayingMark(id: $0.id, isPlaying: playback.isPlaying) },
                    actions: actions, artwork: covers.map { TrackTable.Artwork(covers: $0, albumTrackIDs: playback.albumTrackIDs) },
                    downloads: app.session?.downloads, displaySettings: displaySettings
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            StatusBar(
                text: status(shown), tools: covers == nil ? .tracks : .albumList,
                filter: covers == nil ? $filterText : nil, trackDisplaySection: displaySettings.section
            )
        }
        .task(id: query) {
            guard content.isLoaded else { return }
            let query = query
            if !arranged.isReady, let cached = Self.recent[query] {
                arranged = cached
                updateSelectionTotals()
                registerStartList()
                return
            }
            let clock = ContinuousClock()
            let started = clock.now
            let filter = shownFilter
            var result = await Self.arrange(content.tracks, filter: filter, sort: sort)
            guard !Task.isCancelled else { return }
            result.generation = arranged.generation + 1
            let sameLayout = arranged.isReady && arranged.filter == filter && arranged.sort == sort
            result.layout = arranged.layout + (sameLayout ? 0 : 1)
            arranged = result
            Self.remember(result, for: query)
            let elapsed = clock.now - started
            let milliseconds = Int(elapsed.components.seconds) * 1000 + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
            Self.log.info("Song list: \(result.rows.count) of \(content.tracks.count) rows in \(milliseconds) ms")
            updateSelectionTotals()
            registerStartList()
        }
        .trackMenuContext(TrackMenuContext(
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

    private func playSelection() {
        let ids = orderedSelection(selection)
        if ids.count == 1, let row = arranged.rows.firstIndex(where: { $0.id == ids[0] }) {
            playback.play(trackIDs: arranged.rows.map(\.id), startAt: row)
        } else {
            playback.play(trackIDs: ids, startAt: 0)
        }
    }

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

    private func orderedSelection(_ ids: Set<TrackRow.ID>) -> [String] {
        ids.count <= 1 ? Array(ids) : arranged.rows.lazy.map(\.id).filter(ids.contains)
    }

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

    private func patch(_ ids: [String], _ change: (inout TrackRow) -> Void) {
        let ids = Set(ids)
        for index in arranged.rows.indices where ids.contains(arranged.rows[index].id) {
            change(&arranged.rows[index])
        }
        arranged.generation += 1
        Self.remember(arranged, for: query)
    }

    private static func remember(_ arranged: Arranged, for query: Query) {
        guard query.filter.search.isEmpty else { return }
        recent = recent.filter { $0.key.revision == query.revision }
        if recent.count >= recentLimit, recent[query] == nil {
            recent.removeAll()
        }
        recent[query] = arranged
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

    private func status(_ shown: Arranged) -> String {
        guard shown.isReady else { return "" }
        if let selectionTotals {
            let count = selectionTotals.count.formatted()
            let total = shown.rows.count.formatted()
            return String(localized: "\(count) of \(total) songs selected") + ", "
                + Formats.totalDuration(seconds: selectionTotals.duration) + ", " + Formats.size(bytes: selectionTotals.size)
        }
        return Formats.summary(tracks: shown.rows.count, seconds: shown.duration, bytes: shown.size)
    }
}
#endif

