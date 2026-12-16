import LibraryStore
import Observation
import SwiftUI

/// Listen, die sich aus der Mediathek selbst füllen, wie die intelligenten Wiedergabelisten von iTunes.
enum SmartList: String, CaseIterable, Identifiable, Hashable, Sendable {
    case favorites
    case recentlyAdded
    case recentlyPlayed
    case mostPlayed
    case topRated

    var id: String { rawValue }

    var title: String {
        switch self {
        case .favorites: "Favoriten"
        case .recentlyAdded: "Zuletzt hinzugefügt"
        case .recentlyPlayed: "Zuletzt gespielt"
        case .mostPlayed: "Meistgespielt"
        case .topRated: "Top-Bewertungen"
        }
    }

    var systemImage: String {
        switch self {
        case .favorites: "heart"
        case .recentlyAdded: "plus.circle"
        case .recentlyPlayed: "clock.arrow.circlepath"
        case .mostPlayed: "chart.bar"
        case .topRated: "star"
        }
    }

    /// Was die Liste zeigt, wenn sie leer ist.
    var emptyDescription: String {
        switch self {
        case .favorites: "Markiere Titel mit dem Herz, dann erscheinen sie hier."
        case .recentlyAdded: "Neue Titel auf dem Server erscheinen hier nach dem nächsten Abgleich."
        case .recentlyPlayed: "Titel, die du hörst, erscheinen hier."
        case .mostPlayed: "Sobald du Titel gehört hast, stehen hier die 25 meistgespielten."
        case .topRated: "Titel mit vier oder fünf Sternen erscheinen hier."
        }
    }

    /// Die Titel der Liste in ihrer Reihenfolge.
    nonisolated func trackIDs(in tracks: [TrackRow]) -> [String] {
        switch self {
        case .favorites:
            return tracks.filter(\.isStarred).sorted(using: TrackSort(.albumArtist)).map(\.id)
        case .recentlyAdded:
            // Was zuletzt kam, oben; innerhalb eines Albums in Albumreihenfolge.
            return tracks.filter { $0.dateAdded != nil }
                .sorted { a, b in
                    if a.dateAdded != b.dateAdded { return a.dateAdded! > b.dateAdded! }
                    return (a.albumSort, a.discNumber, a.trackNumber) < (b.albumSort, b.discNumber, b.trackNumber)
                }
                .prefix(Self.recentLimit).map(\.id)
        case .recentlyPlayed:
            return tracks.filter { $0.lastPlayed != nil }
                .sorted { $0.lastPlayed! > $1.lastPlayed! }
                .prefix(Self.recentLimit).map(\.id)
        case .mostPlayed:
            return tracks.filter { $0.playCount > 0 }
                .sorted { $0.playCount != $1.playCount ? $0.playCount > $1.playCount : $0.sortTitle < $1.sortTitle }
                .prefix(25).map(\.id)
        case .topRated:
            return tracks.filter { $0.rating >= 4 }
                .sorted { $0.rating != $1.rating ? $0.rating > $1.rating : $0.sortTitle < $1.sortTitle }
                .map(\.id)
        }
    }

    private nonisolated static let recentLimit = 200
}

/// Der Inhalt aller intelligenten Listen, neu gerechnet, wenn sich die Mediathek ändert.
@Observable
final class SmartLists {
    private(set) var trackIDs: [SmartList: [String]] = [:]
    @ObservationIgnored private var revision = -1

    func count(_ list: SmartList) -> Int { trackIDs[list]?.count ?? 0 }

    func update(from content: LibraryContent) async {
        guard content.isLoaded, content.revision != revision else { return }
        let revision = content.revision
        let result = await Self.compute(content.tracks)
        // Inzwischen kam eine neuere Fassung; deren Rechnung läuft schon.
        guard revision == content.revision else { return }
        self.revision = revision
        trackIDs = result
    }

    @concurrent
    private nonisolated static func compute(_ tracks: [TrackRow]) async -> [SmartList: [String]] {
        var result: [SmartList: [String]] = [:]
        for list in SmartList.allCases { result[list] = list.trackIDs(in: tracks) }
        return result
    }
}

/// Die Titel einer intelligenten Liste: dieselbe Tabelle wie die Titelliste, in der Reihenfolge der Liste.
struct SmartListView: View {
    let list: SmartList
    let lists: SmartLists
    let session: AppModel.Session
    let search: String

    @State private var arranged = Arranged()
    @State private var selection = Set<String>()
    @State private var sort: TrackSort?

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

    var body: some View {
        let inputs = Inputs(trackIDs: lists.trackIDs[list] ?? [], revision: content.revision, search: search, sort: sort)
        Group {
            if arranged.isReady, arranged.rows.isEmpty {
                if arranged.total > 0 {
                    ContentUnavailableView.search(text: search)
                } else {
                    ContentUnavailableView(list.title, systemImage: list.systemImage, description: Text(list.emptyDescription))
                }
            } else {
                TrackTable(
                    rows: arranged.rows, generation: arranged.generation, layout: arranged.layout,
                    selection: $selection, sort: $sort, content: content, playlists: session.playlists, onReveal: reveal,
                    onRate: { content.setRating($0, for: targets(clicked: $1)) },
                    onStar: { content.setStarred($0, for: targets(clicked: $1)) },
                    nowPlaying: playback.track.map { NowPlayingMark(id: $0.id, isPlaying: playback.isPlaying) },
                    actions: TrackTable.Actions(
                        play: { row in playback.play(trackIDs: arranged.rows.map(\.id), startAt: row) },
                        playOnly: { playback.play(trackIDs: $0, startAt: 0) },
                        playNext: { playback.playNext($0) },
                        enqueue: { playback.enqueue($0) },
                        togglePlayPause: { playback.togglePlayPause() }
                    ),
                    // Nur für die Nummernspalte; bearbeiten lässt sich die Liste nicht.
                    playlist: TrackTable.PlaylistEditing(
                        keys: arranged.rows.map(\.id), numbers: arranged.numbers, canEdit: false, canReorder: false,
                        move: { _, _ in }, remove: { _ in }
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
        .onChange(of: selection) { registerStartList() }
        .focusedSceneValue(\.trackMenu, TrackMenuContext(
            ids: selection, ordered: { arranged.rows.map(\.id).filter { selection.contains($0) } }, content: content,
            playlists: session.playlists, reveal: reveal, playback: playback, play: { playSelection() }, move: nil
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

    /// Solange nichts läuft, startet „Wiedergabe“ diese Liste, beim ausgewählten Titel oder vorn.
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
