import LibraryStore
import Observation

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
