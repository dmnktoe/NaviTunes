import Foundation

public struct SmartPlaylistDefinition: Sendable, Codable, Hashable, Identifiable {
    public enum Match: String, Sendable, Codable, CaseIterable {
        case all
        case any
    }

    public var id: String
    public var name: String
    public var match: Match
    public var rules: [SmartPlaylistRule]
    public var limit: Int?
    public var order: SmartPlaylistOrder

    public init(
        id: String = UUID().uuidString, name: String, match: Match = .all, rules: [SmartPlaylistRule] = [],
        limit: Int? = nil, order: SmartPlaylistOrder = .field(.albumArtist, descending: false)
    ) {
        self.id = id
        self.name = name
        self.match = match
        self.rules = rules
        self.limit = limit
        self.order = order
    }

    public func matches(_ track: TrackRow, now: Date) -> Bool {
        let prepared = rules.map { $0.prepared(now: now) }
        return Self.matches(track, prepared, match: match)
    }

    public func trackIDs(in tracks: [TrackRow], now: Date) -> [String] {
        let prepared = rules.map { $0.prepared(now: now) }
        let matching = tracks.filter { Self.matches($0, prepared, match: match) }
        let ordered = order.apply(to: matching)
        guard let limit else { return ordered.map(\.id) }
        return ordered.prefix(max(0, limit)).map(\.id)
    }

    private static func matches(_ track: TrackRow, _ rules: [SmartPlaylistRule.Prepared], match: Match) -> Bool {
        guard !rules.isEmpty else { return true }
        switch match {
        case .all: return rules.allSatisfy { $0.matches(track) }
        case .any: return rules.contains { $0.matches(track) }
        }
    }
}

public struct SmartPlaylistRule: Sendable, Codable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable {
        case text
        case number
        case date
        case boolean

        public var operators: [Operator] {
            switch self {
            case .text: [.contains, .doesNotContain, .equals, .notEquals, .beginsWith]
            case .number: [.equals, .greaterThan, .lessThan, .inRange]
            case .date: [.inLast, .notInLast, .before, .after]
            case .boolean: [.isTrue, .isFalse]
            }
        }
    }

    public enum Field: String, Sendable, Codable, CaseIterable {
        case title
        case artist
        case album
        case albumArtist
        case genre
        case year
        case rating
        case playCount
        case favorite
        case dateAdded
        case lastPlayed
        case duration
        case bitRate
        case format

        public var kind: Kind {
            switch self {
            case .title, .artist, .album, .albumArtist, .genre, .format: .text
            case .year, .rating, .playCount, .duration, .bitRate: .number
            case .dateAdded, .lastPlayed: .date
            case .favorite: .boolean
            }
        }
    }

    public enum Operator: String, Sendable, Codable, CaseIterable {
        case contains
        case doesNotContain
        case equals
        case notEquals
        case beginsWith
        case greaterThan
        case lessThan
        case inRange
        case inLast
        case notInLast
        case before
        case after
        case isTrue
        case isFalse
    }

    public struct Value: Sendable, Codable, Hashable {
        public var text: String
        public var number: Int
        public var upperBound: Int
        public var date: Date

        public init(text: String = "", number: Int = 0, upperBound: Int = 0, date: Date = Date()) {
            self.text = text
            self.number = number
            self.upperBound = upperBound
            self.date = date
        }
    }

    public var id: UUID
    public var field: Field {
        didSet {
            if !field.kind.operators.contains(comparison) { comparison = field.kind.operators[0] }
        }
    }
    public var comparison: Operator
    public var value: Value

    public init(id: UUID = UUID(), field: Field, comparison: Operator? = nil, value: Value = Value()) {
        self.id = id
        self.field = field
        if let comparison, field.kind.operators.contains(comparison) {
            self.comparison = comparison
        } else {
            self.comparison = field.kind.operators[0]
        }
        self.value = value
    }

    public func matches(_ track: TrackRow, now: Date) -> Bool {
        prepared(now: now).matches(track)
    }

    func prepared(now: Date) -> Prepared {
        Prepared(rule: self, needle: SortKey.fold(value.text), now: now)
    }

    struct Prepared: Sendable {
        let rule: SmartPlaylistRule
        let needle: String
        let now: Date

        func matches(_ track: TrackRow) -> Bool {
            switch rule.field.kind {
            case .text: matchesText(track)
            case .number: matchesNumber(Self.number(rule.field, track))
            case .date: matchesDate(Self.date(rule.field, track))
            case .boolean: matchesBoolean(track.isStarred)
            }
        }

        private func matchesText(_ track: TrackRow) -> Bool {
            let values = Self.texts(rule.field, track).map(SortKey.fold)
            switch rule.comparison {
            case .contains: return values.contains { Self.contains($0, needle) }
            case .doesNotContain: return !values.contains { Self.contains($0, needle) }
            case .equals: return values.contains(needle)
            case .notEquals: return !values.contains(needle)
            case .beginsWith: return values.contains { needle.isEmpty || $0.hasPrefix(needle) }
            default: return false
            }
        }

        private func matchesNumber(_ number: Int) -> Bool {
            let value = rule.value
            switch rule.comparison {
            case .equals: return number == value.number
            case .greaterThan: return number > value.number
            case .lessThan: return number < value.number
            case .inRange:
                return min(value.number, value.upperBound) <= number && number <= max(value.number, value.upperBound)
            default: return false
            }
        }

        private func matchesDate(_ date: Date?) -> Bool {
            let cutoff = now.addingTimeInterval(-Double(max(0, rule.value.number)) * 86_400)
            switch rule.comparison {
            case .inLast:
                guard let date else { return false }
                return date >= cutoff
            case .notInLast:
                guard let date else { return true }
                return date < cutoff
            case .before:
                guard let date else { return false }
                return date < rule.value.date
            case .after:
                guard let date else { return false }
                return date > rule.value.date
            default:
                return false
            }
        }

        private func matchesBoolean(_ flag: Bool) -> Bool {
            switch rule.comparison {
            case .isTrue: flag
            case .isFalse: !flag
            default: false
            }
        }

        private static func contains(_ text: String, _ needle: String) -> Bool {
            needle.isEmpty || text.contains(needle)
        }

        private static func texts(_ field: Field, _ track: TrackRow) -> [String] {
            switch field {
            case .title: return [track.title]
            case .artist: return [track.artist]
            case .album: return [track.album]
            case .albumArtist: return [track.albumArtist]
            case .format: return [track.suffix]
            case .genre:
                let genres = GenreList.split(track.genresJoined)
                return genres.isEmpty ? [track.genre] : genres
            default: return []
            }
        }

        private static func number(_ field: Field, _ track: TrackRow) -> Int {
            switch field {
            case .year: track.year
            case .rating: track.rating
            case .playCount: track.playCount
            case .duration: track.duration
            case .bitRate: track.bitRate
            default: 0
            }
        }

        private static func date(_ field: Field, _ track: TrackRow) -> Date? {
            switch field {
            case .dateAdded: track.dateAdded
            case .lastPlayed: track.lastPlayed
            default: nil
            }
        }
    }
}

public enum SmartPlaylistOrder: Sendable, Codable, Hashable {
    case field(TrackSortField, descending: Bool)
    case random(seed: UInt32)

    public static func randomSeed() -> UInt32 {
        UInt32.random(in: UInt32.min...UInt32.max)
    }

    public func apply(to rows: [TrackRow]) -> [TrackRow] {
        switch self {
        case .field(let field, let descending):
            return rows.sorted(using: TrackSort(field, order: descending ? .reverse : .forward))
        case .random(let seed):
            let keyed: [(key: UInt64, row: TrackRow)] = rows.map { (Self.shuffleKey(seed: seed, id: $0.id), $0) }
            return keyed.sorted { ($0.key, $0.row.id) < ($1.key, $1.row.id) }.map { $0.row }
        }
    }

    static func shuffleKey(seed: UInt32, id: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325 ^ UInt64(seed)
        for byte in id.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        hash = (hash ^ (hash >> 30)) &* 0xbf58_476d_1ce4_e5b9
        hash = (hash ^ (hash >> 27)) &* 0x94d0_49bb_1331_11eb
        return hash ^ (hash >> 31)
    }
}

public enum BuiltInSmartListRules {
    public static let recentLimit = 200
    public static let mostPlayedLimit = 25

    public static func favorites(in tracks: [TrackRow]) -> [String] {
        tracks.filter(\.isStarred).sorted(using: TrackSort(.albumArtist)).map(\.id)
    }

    public static func recentlyAdded(in tracks: [TrackRow]) -> [String] {
        tracks.compactMap { row in row.dateAdded.map { ($0, row) } }
            .sorted { a, b in
                if a.0 != b.0 { return a.0 > b.0 }
                return (a.1.albumSort, a.1.discNumber, a.1.trackNumber) < (b.1.albumSort, b.1.discNumber, b.1.trackNumber)
            }
            .prefix(recentLimit).map { $0.1.id }
    }

    public static func recentlyPlayed(in tracks: [TrackRow], since start: Date?) -> [String] {
        tracks.compactMap { row in row.lastPlayed.map { ($0, row) } }
            .filter { $0.0 > start ?? .distantPast }
            .sorted { $0.0 > $1.0 }
            .prefix(recentLimit).map { $0.1.id }
    }

    public static func mostPlayed(in tracks: [TrackRow]) -> [String] {
        tracks.filter { $0.playCount > 0 }
            .sorted { $0.playCount != $1.playCount ? $0.playCount > $1.playCount : $0.sortTitle < $1.sortTitle }
            .prefix(mostPlayedLimit).map(\.id)
    }

    public static func topRated(in tracks: [TrackRow]) -> [String] {
        tracks.filter { $0.rating >= 4 }
            .sorted { $0.rating != $1.rating ? $0.rating > $1.rating : $0.sortTitle < $1.sortTitle }
            .map(\.id)
    }
}

