import Foundation

// Smart playlists that people define themselves with rules, as in iTunes. Everything here is a plain
// value: the definitions are stored as JSON on the device (`SmartPlaylistFile`) and evaluated in the
// background against the rows in memory.

/// A smart playlist defined by rules.
public struct SmartPlaylistDefinition: Sendable, Codable, Hashable, Identifiable {
    /// Whether a track has to match every rule or one of them.
    public enum Match: String, Sendable, Codable, CaseIterable {
        case all
        case any
    }

    public var id: String
    public var name: String
    public var match: Match
    public var rules: [SmartPlaylistRule]
    /// The most tracks the list holds; `nil` for no limit. With a limit, `order` decides which tracks are picked.
    public var limit: Int?
    /// The order in which tracks are picked for the limit and then shown.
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

    /// Whether the track belongs in the list. Without rules every track does.
    public func matches(_ track: TrackRow, now: Date) -> Bool {
        let prepared = rules.map { $0.prepared(now: now) }
        return Self.matches(track, prepared, match: match)
    }

    /// The list's tracks in their order, at most `limit` of them.
    public func trackIDs(in tracks: [TrackRow], now: Date) -> [String] {
        // Fold the rule values once instead of once per track.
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

/// One condition of a smart playlist: field, operator and value.
public struct SmartPlaylistRule: Sendable, Codable, Hashable, Identifiable {
    /// What kind of value a field holds; it decides the operators and the value control.
    public enum Kind: Sendable, Hashable {
        case text
        case number
        case date
        case boolean

        /// The operators that fit, in menu order.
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
        /// Seconds
        case duration
        /// kbit/s
        case bitRate
        /// The file suffix, such as "flac" or "mp3".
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
        // Text
        case contains
        case doesNotContain
        /// "is", for text and numbers.
        case equals
        case notEquals
        case beginsWith
        // Numbers
        case greaterThan
        case lessThan
        /// Between `number` and `upperBound`, both included.
        case inRange
        // Dates
        /// In the last `number` days.
        case inLast
        /// Not in the last `number` days, or never.
        case notInLast
        case before
        case after
        // Boolean
        case isTrue
        case isFalse
    }

    /// The value a rule compares with. Each operator uses only the part it needs, so the other parts
    /// survive when someone switches between operators in the editor.
    public struct Value: Sendable, Codable, Hashable {
        public var text: String
        /// The number, or the number of days for `inLast` and `notInLast`, or the lower bound of `inRange`.
        public var number: Int
        /// The upper bound of `inRange`.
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
    /// Changing the field keeps the operator if it still fits and otherwise picks the first one that does.
    public var field: Field {
        didSet {
            if !field.kind.operators.contains(comparison) { comparison = field.kind.operators[0] }
        }
    }
    public var comparison: Operator
    public var value: Value

    /// - Parameter comparison: The operator; `nil` or one that does not fit the field picks the field's first.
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

    /// Whether the track meets this rule.
    public func matches(_ track: TrackRow, now: Date) -> Bool {
        prepared(now: now).matches(track)
    }

    func prepared(now: Date) -> Prepared {
        Prepared(rule: self, needle: SortKey.fold(value.text), now: now)
    }

    /// A rule with its text folded once, for matching many tracks.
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
            // A track with several genres matches "contains" if one of them does, and
            // "does not contain" only if none does.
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

/// The order of a smart playlist: by a column, or random.
public enum SmartPlaylistOrder: Sendable, Codable, Hashable {
    /// Sorted like the track list by this column (`TrackSort`).
    case field(TrackSortField, descending: Bool)
    /// Shuffled, but the same every time for the same seed: the list does not reshuffle with every sync.
    case random(seed: UInt32)

    public static func randomSeed() -> UInt32 {
        UInt32.random(in: UInt32.min...UInt32.max)
    }

    /// The rows in this order.
    public func apply(to rows: [TrackRow]) -> [TrackRow] {
        switch self {
        case .field(let field, let descending):
            return rows.sorted(using: TrackSort(field, order: descending ? .reverse : .forward))
        case .random(let seed):
            // Each track's position depends only on the seed and its ID, so adding a track to the
            // library does not reshuffle the others.
            let keyed: [(key: UInt64, row: TrackRow)] = rows.map { (Self.shuffleKey(seed: seed, id: $0.id), $0) }
            return keyed.sorted { ($0.key, $0.row.id) < ($1.key, $1.row.id) }.map { $0.row }
        }
    }

    /// FNV-1a over the ID, finished with the SplitMix64 mixer. `Hasher` would not do: it is seeded per process.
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

/// The rules of the five built-in smart lists (favorites, recently added, recently played, most played,
/// top rated). The app's `SmartList` shows them.
public enum BuiltInSmartListRules {
    /// The most tracks "Recently Added" and "Recently Played" hold.
    public static let recentLimit = 200
    /// The most tracks "Most Played" holds.
    public static let mostPlayedLimit = 25

    /// Starred tracks, ordered like the library by album artist.
    public static func favorites(in tracks: [TrackRow]) -> [String] {
        tracks.filter(\.isStarred).sorted(using: TrackSort(.albumArtist)).map(\.id)
    }

    /// Newest first; within an album in album order.
    public static func recentlyAdded(in tracks: [TrackRow]) -> [String] {
        tracks.compactMap { row in row.dateAdded.map { ($0, row) } }
            .sorted { a, b in
                if a.0 != b.0 { return a.0 > b.0 }
                return (a.1.albumSort, a.1.discNumber, a.1.trackNumber) < (b.1.albumSort, b.1.discNumber, b.1.trackNumber)
            }
            .prefix(recentLimit).map { $0.1.id }
    }

    /// Last played first.
    public static func recentlyPlayed(in tracks: [TrackRow]) -> [String] {
        tracks.compactMap { row in row.lastPlayed.map { ($0, row) } }
            .sorted { $0.0 > $1.0 }
            .prefix(recentLimit).map { $0.1.id }
    }

    /// Played at least once, most plays first; on a tie by title.
    public static func mostPlayed(in tracks: [TrackRow]) -> [String] {
        tracks.filter { $0.playCount > 0 }
            .sorted { $0.playCount != $1.playCount ? $0.playCount > $1.playCount : $0.sortTitle < $1.sortTitle }
            .prefix(mostPlayedLimit).map(\.id)
    }

    /// Four or five stars, best first; on a tie by title.
    public static func topRated(in tracks: [TrackRow]) -> [String] {
        tracks.filter { $0.rating >= 4 }
            .sorted { $0.rating != $1.rating ? $0.rating > $1.rating : $0.sortTitle < $1.sortTitle }
            .map(\.id)
    }
}
