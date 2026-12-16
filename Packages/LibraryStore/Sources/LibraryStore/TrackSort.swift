import Foundation

/// Wonach sich die Titelliste sortieren lässt (eine Spalte je Fall).
public enum TrackSortField: String, Sendable, Codable, CaseIterable {
    case title
    case artist
    case album
    case albumArtist
    case genre
    case year
    case trackNumber
    case duration
    case rating
    case favorite
    case playCount
    case dateAdded
    case lastPlayed
    case bitRate
    case format
    case size
}

/// Sortierung der Titelliste nach den Regeln von iTunes: Die gewählte Spalte entscheidet,
/// bei Gleichstand bleiben Alben zusammen und in Titelreihenfolge.
///
/// „Absteigend“ dreht nur die gewählte Spalte um. Innerhalb eines Albums bleibt die Reihenfolge
/// der Titel aufsteigend, damit sich ein Album auch dann von vorn nach hinten hören lässt.
public struct TrackSort: SortComparator, Sendable, Hashable, Codable {
    public var field: TrackSortField
    public var order: SortOrder

    public init(_ field: TrackSortField, order: SortOrder = .forward) {
        self.field = field
        self.order = order
    }

    public func compare(_ lhs: TrackRow, _ rhs: TrackRow) -> ComparisonResult {
        let primary = primary(lhs, rhs)
        if primary != .orderedSame {
            return order == .forward ? primary : primary.reversed
        }
        return tieBreak(lhs, rhs)
    }

    private func primary(_ a: TrackRow, _ b: TrackRow) -> ComparisonResult {
        switch field {
        case .title: Self.compare(a.sortTitle, b.sortTitle)
        case .artist: Self.compare(a.artistSort, b.artistSort)
        case .album: Self.compare(a.albumSort, b.albumSort)
        case .albumArtist: Self.compare(a.albumArtistSort, b.albumArtistSort)
        case .genre: Self.compare(SortKey.fold(a.genre), SortKey.fold(b.genre))
        case .year: Self.compare(a.year, b.year)
        case .trackNumber: Self.compare(a.trackNumber, b.trackNumber)
        case .duration: Self.compare(a.duration, b.duration)
        case .rating: Self.compare(a.rating, b.rating)
        case .favorite: Self.compare(a.isStarred ? 1 : 0, b.isStarred ? 1 : 0)
        case .playCount: Self.compare(a.playCount, b.playCount)
        case .dateAdded: Self.compare(a.dateAdded ?? .distantPast, b.dateAdded ?? .distantPast)
        case .lastPlayed: Self.compare(a.lastPlayed ?? .distantPast, b.lastPlayed ?? .distantPast)
        case .bitRate: Self.compare(a.bitRate, b.bitRate)
        case .format: Self.compare(a.suffix, b.suffix)
        case .size: Self.compare(a.size, b.size)
        }
    }

    /// Reihenfolge bei Gleichstand, immer aufsteigend.
    private func tieBreak(_ a: TrackRow, _ b: TrackRow) -> ComparisonResult {
        var keys: [ComparisonResult] {
            switch field {
            case .album:
                [Self.compare(a.albumArtistSort, b.albumArtistSort)]
            case .albumArtist:
                []
            default:
                // Nach Titelname gleichauf: erst der Interpret. Sonst: Interpret, dann dessen Alben.
                [Self.compare(a.artistSort, b.artistSort)]
            }
        }
        for result in keys where result != .orderedSame {
            return result
        }
        return Self.albumOrder(a, b)
    }

    /// Album, darin Disc und Titelnummer; zuletzt die ID, damit die Reihenfolge immer eindeutig ist.
    static func albumOrder(_ a: TrackRow, _ b: TrackRow) -> ComparisonResult {
        var result = compare(a.albumSort, b.albumSort)
        if result != .orderedSame { return result }
        result = compare(a.albumID ?? "", b.albumID ?? "")
        if result != .orderedSame { return result }
        result = compare(a.discNumber, b.discNumber)
        if result != .orderedSame { return result }
        result = compare(a.trackNumber, b.trackNumber)
        if result != .orderedSame { return result }
        result = compare(a.sortTitle, b.sortTitle)
        if result != .orderedSame { return result }
        return compare(a.id, b.id)
    }

    private static func compare<Value: Comparable>(_ a: Value, _ b: Value) -> ComparisonResult {
        a < b ? .orderedAscending : (a > b ? .orderedDescending : .orderedSame)
    }
}

extension ComparisonResult {
    var reversed: ComparisonResult {
        switch self {
        case .orderedAscending: .orderedDescending
        case .orderedDescending: .orderedAscending
        case .orderedSame: .orderedSame
        }
    }
}
