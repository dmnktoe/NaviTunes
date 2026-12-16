import LibraryStore
import NaviTunesUI
import SwiftData
import SwiftUI

/// Die Titel einer Wiedergabeliste: dieselbe Tabelle wie die Titelliste, dazu die Reihenfolge der Liste,
/// Umsortieren durch Ziehen und Entfernen.
struct PlaylistView: View {
    let playlistID: String
    let session: AppModel.Session
    let search: String

    @Query private var playlists: [LibraryPlaylist]
    @State private var arranged = Arranged()
    @State private var selection = Set<String>()
    @State private var sort: TrackSort?

    /// Ein Platz in der Liste.
    struct Entry {
        /// Eindeutig in der Liste, auch wenn derselbe Titel mehrfach vorkommt.
        var key: String
        /// Stelle in der Liste des Servers, gezählt ab 0.
        var index: Int
        var row: TrackRow
    }

    struct Arranged {
        var entries: [Entry] = []
        var rows: [TrackRow] = []
        var keys: [String] = []
        var numbers: [Int] = []
        /// Zahl der Titel vor dem Suchen.
        var total = 0
        var duration = 0
        var size = 0
        var isReady = false
        var generation = 0
        var layout = 0
    }

    /// Alles, wovon die gezeigten Zeilen abhängen.
    private struct Inputs: Equatable {
        var trackIDs: [String]
        var revision: Int
        var isLoaded: Bool
        var search: String
        var sort: TrackSort?
    }

    init(playlistID: String, session: AppModel.Session, search: String) {
        self.playlistID = playlistID
        self.session = session
        self.search = search
        _playlists = Query(filter: #Predicate<LibraryPlaylist> { $0.id == playlistID })
        _sort = State(initialValue: Self.storedSort(for: playlistID))
    }

    private var model: PlaylistsModel { session.playlists }
    private var content: LibraryContent { session.content }
    private var playback: Playback { session.playback }

    /// Der Inhalt, wie er gerade gilt: eine eben gemachte Änderung vor dem Stand des Spiegels.
    private var trackIDs: [String] {
        model.pendingTracks[playlistID] ?? playlists.first?.trackIDs ?? []
    }

    private var canEdit: Bool { playlists.first.map { !$0.isReadOnly } ?? false }
    private var canReorder: Bool { sort == nil && TrackFilter(search: search).isEmpty }

    var body: some View {
        let inputs = Inputs(
            trackIDs: trackIDs, revision: content.revision, isLoaded: content.isLoaded, search: search, sort: sort
        )
        Group {
            if arranged.isReady, arranged.rows.isEmpty {
                emptyState
            } else {
                TrackTable(
                    rows: arranged.rows, generation: arranged.generation, layout: arranged.layout,
                    selection: $selection, sort: $sort, content: content, playlists: model, onReveal: reveal,
                    onRate: { content.setRating($0, for: targets(clicked: $1)) },
                    onStar: { content.setStarred($0, for: targets(clicked: $1)) },
                    nowPlaying: playback.track.map { NowPlayingMark(id: $0.id, isPlaying: playback.isPlaying) },
                    actions: actions,
                    playlist: TrackTable.PlaylistEditing(
                        keys: arranged.keys, numbers: arranged.numbers, canEdit: canEdit, canReorder: canReorder,
                        move: { move($0, to: $1) }, remove: { remove($0) }
                    )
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
        .onChange(of: sort) { _, new in Self.store(new, for: playlistID) }
        .onChange(of: selection) { registerStartList() }
        .focusedSceneValue(\.trackMenu, TrackMenuContext(
            ids: Set(selectedEntries.map(\.row.id)), ordered: { selectedEntries.map(\.row.id) }, content: content,
            playlists: model, reveal: reveal, playback: playback, play: { playSelection() },
            move: canEdit && canReorder && !selection.isEmpty ? { moveSelection(by: $0) } : nil
        ))
    }

    @ViewBuilder
    private var emptyState: some View {
        if arranged.total > 0 {
            ContentUnavailableView.search(text: search)
        } else {
            ContentUnavailableView(
                "Leere Wiedergabeliste", systemImage: "music.note.list",
                description: Text(canEdit
                    ? "Ziehe Titel aus der Mediathek auf die Liste oder wähle „Zur Wiedergabeliste hinzufügen“."
                    : "Diese Liste verwaltet der Server.")
            )
        }
    }

    // MARK: - Zeilen

    private func arrange(_ inputs: Inputs, layoutChanged: Bool) {
        guard inputs.isLoaded else { return }
        var seen: [String: Int] = [:]
        var entries: [Entry] = []
        entries.reserveCapacity(inputs.trackIDs.count)
        // Titel, die es in der Mediathek nicht mehr gibt, fallen heraus; die Nummern bleiben die der Liste.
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
            // Gleiche Titel behalten untereinander die Reihenfolge der Liste.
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
        registerStartList()
    }

    private var selectedEntries: [Entry] {
        selection.isEmpty ? [] : arranged.entries.filter { selection.contains($0.key) }
    }

    /// Ein Klick auf Sterne in einer ausgewählten Zeile gilt für die ganze Auswahl, sonst nur für diesen Titel.
    private func targets(clicked id: String) -> [String] {
        let selected = selectedEntries.map(\.row.id)
        return selected.count > 1 && selected.contains(id) ? Array(Set(selected)) : [id]
    }

    // MARK: - Abspielen

    private var actions: TrackTable.Actions {
        TrackTable.Actions(
            play: { row in playback.play(trackIDs: arranged.rows.map(\.id), startAt: row) },
            playOnly: { playback.play(trackIDs: $0, startAt: 0) },
            playNext: { playback.playNext($0) },
            enqueue: { playback.enqueue($0) },
            togglePlayPause: { playback.togglePlayPause() }
        )
    }

    /// „Wiedergeben“ aus dem Menü: ein ausgewählter Titel startet die Liste ab dort, mehrere spielen nur sich selbst.
    private func playSelection() {
        let selected = selectedEntries
        if selected.count == 1, let row = arranged.entries.firstIndex(where: { $0.key == selected[0].key }) {
            playback.play(trackIDs: arranged.rows.map(\.id), startAt: row)
        } else {
            playback.play(trackIDs: selected.map(\.row.id), startAt: 0)
        }
    }

    /// Solange nichts läuft, startet „Wiedergabe“ diese Liste, beim ausgewählten Titel oder vorn.
    private func registerStartList() {
        guard arranged.isReady else { return }
        let ids = arranged.rows.map(\.id)
        let start = selection.isEmpty ? nil : arranged.keys.firstIndex { selection.contains($0) }
        playback.startList = { (ids, start) }
    }

    private func reveal(_ selection: BrowserSelection) {
        model.reveal = selection
        model.selection = .music
    }

    // MARK: - Bearbeiten

    /// Zieht Zeilen vor die Zielzeile. Gerechnet wird auf der ganzen Liste des Servers, damit dort auch
    /// Titel stehen bleiben, die diese Mediathek gerade nicht kennt.
    private func move(_ rows: IndexSet, to target: Int) {
        let entries = arranged.entries
        let ids = trackIDs
        let moving = rows.filter { $0 < entries.count }.map { entries[$0].index }
        let destination = target < entries.count ? entries[target].index : ids.count
        model.setTracks(PlaylistOrder.moving(moving, before: destination, in: ids), for: playlistID)
    }

    /// Schiebt die Auswahl um einen Platz nach oben (−1) oder unten (+1): Umsortieren ohne Maus.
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
        let entries = arranged.entries
        let removing = rows.filter { $0 < entries.count }.map { entries[$0].index }
        selection = []
        model.setTracks(PlaylistOrder.removing(removing, from: trackIDs), for: playlistID)
    }

    // MARK: - Sortierung merken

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

    // MARK: - Statuszeile

    private var status: String {
        guard arranged.isReady else { return "" }
        let selected = selectedEntries
        if selected.count > 1 {
            return "\(selected.count.formatted()) von \(arranged.rows.count.formatted()) Titeln ausgewählt, "
                + Formats.totalDuration(seconds: selected.reduce(0) { $0 + $1.row.duration }) + ", "
                + Formats.size(bytes: selected.reduce(0) { $0 + $1.row.size })
        }
        return Formats.summary(tracks: arranged.rows.count, seconds: arranged.duration, bytes: arranged.size)
    }
}
