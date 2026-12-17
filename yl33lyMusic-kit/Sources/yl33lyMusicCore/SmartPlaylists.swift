import Foundation
import LibraryStore
import Observation
import OSLog

@Observable
public final class SmartPlaylists {
    public nonisolated struct Draft: Identifiable, Hashable, Sendable {
        public var definition: SmartPlaylistDefinition
        public var isNew: Bool

        public var id: String { definition.id }

        public init(definition: SmartPlaylistDefinition, isNew: Bool) {
            self.definition = definition
            self.isNew = isNew
        }
    }

    public static let systemImage = "gearshape"

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "SmartPlaylists")

    public private(set) var definitions: [SmartPlaylistDefinition] = []
    public private(set) var trackIDs: [String: [String]] = [:]
    public var draft: Draft?
    public var confirmingDeletion: SmartPlaylistDefinition?

    private let file: SmartPlaylistFile
    private let content: LibraryContent
    @ObservationIgnored private var computed: Stamp?
    @ObservationIgnored private var edits = 0

    private struct Stamp: Equatable {
        var revision: Int
        var edits: Int
    }

    @ObservationIgnored private let notices: NoticeCenter

    public init(location: LibraryLocation, content: LibraryContent, notices: NoticeCenter = NoticeCenter()) {
        file = SmartPlaylistFile(location: location)
        self.content = content
        self.notices = notices
        definitions = Self.sorted(file.load())
    }

    public func definition(_ id: String) -> SmartPlaylistDefinition? {
        definitions.first { $0.id == id }
    }

    public func count(_ id: String) -> Int { trackIDs[id]?.count ?? 0 }

    // MARK: - Contents

    public func update() async {
        guard content.isLoaded else { return }
        let stamp = Stamp(revision: content.revision, edits: edits)
        guard stamp != computed else { return }
        let result = await Self.compute(definitions, tracks: content.tracks, now: Date())
        guard stamp == Stamp(revision: content.revision, edits: edits) else { return }
        computed = stamp
        trackIDs = result
    }

    @concurrent
    private nonisolated static func compute(
        _ definitions: [SmartPlaylistDefinition], tracks: [TrackRow], now: Date
    ) async -> [String: [String]] {
        var result: [String: [String]] = [:]
        for definition in definitions {
            result[definition.id] = definition.trackIDs(in: tracks, now: now)
        }
        return result
    }

    // MARK: - Editing

    public func createNew() {
        let definition = SmartPlaylistDefinition(
            name: String(localized: "Untitled Smart Playlist"),
            rules: [SmartPlaylistRule(field: .genre)]
        )
        draft = Draft(definition: definition, isNew: true)
    }

    public func edit(_ id: String) {
        guard let existing = self.definition(id) else { return }
        draft = Draft(definition: existing, isNew: false)
    }

    public func save(_ definition: SmartPlaylistDefinition) {
        var stored = definition
        let name = stored.name.trimmingCharacters(in: .whitespacesAndNewlines)
        stored.name = name.isEmpty ? String(localized: "Untitled Smart Playlist") : name
        if let index = definitions.firstIndex(where: { $0.id == stored.id }) {
            definitions[index] = stored
        } else {
            definitions.append(stored)
        }
        changed()
    }

    @discardableResult
    public func duplicate(_ id: String) -> String? {
        guard var copy = self.definition(id) else { return nil }
        copy.id = UUID().uuidString
        copy.name = String(localized: "\(copy.name) Copy")
        definitions.append(copy)
        changed()
        return copy.id
    }

    public func delete(_ id: String) {
        definitions.removeAll { $0.id == id }
        trackIDs[id] = nil
        changed()
    }

    private func changed() {
        definitions = Self.sorted(definitions)
        edits += 1
        persist()
        Task { await update() }
    }

    private func persist() {
        do {
            try file.save(definitions)
        } catch {
            notices.post(.smartPlaylistsNotSaved)
            Self.log.error("Saving smart playlists failed: \(String(describing: error), privacy: .private)")
        }
    }

    private static func sorted(_ definitions: [SmartPlaylistDefinition]) -> [SmartPlaylistDefinition] {
        definitions.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }
}

// MARK: - Editor Values

public nonisolated enum SmartPlaylistOrderChoice: Hashable, Sendable, Identifiable {
    case random
    case field(TrackSortField)

    public static let all: [SmartPlaylistOrderChoice] = [.random] + TrackSortField.allCases.map { .field($0) }

    public var id: String {
        switch self {
        case .random: "random"
        case .field(let field): field.rawValue
        }
    }

    public var label: String {
        switch self {
        case .random: String(localized: "Random")
        case .field(let field): field.smartPlaylistLabel
        }
    }
}

extension SmartPlaylistDefinition {
    public nonisolated var orderChoice: SmartPlaylistOrderChoice {
        get {
            switch order {
            case .random: .random
            case .field(let field, _): .field(field)
            }
        }
        set {
            switch newValue {
            case .random:
                if case .random = order { return }
                order = .random(seed: SmartPlaylistOrder.randomSeed())
            case .field(let field):
                order = .field(field, descending: isDescending)
            }
        }
    }

    public nonisolated var isDescending: Bool {
        get {
            if case .field(_, let descending) = order { descending } else { false }
        }
        set {
            if case .field(let field, _) = order { order = .field(field, descending: newValue) }
        }
    }

    public nonisolated var hasLimit: Bool {
        get { limit != nil }
        set { limit = newValue ? (limit ?? 25) : nil }
    }

    public nonisolated var limitValue: Int {
        get { limit ?? 25 }
        set { limit = max(1, newValue) }
    }

    public nonisolated var isRandomOrder: Bool {
        if case .random = order { true } else { false }
    }
}

// MARK: - Labels

extension SmartPlaylistDefinition.Match {
    public nonisolated var label: String {
        switch self {
        case .all: String(localized: "All Rules")
        case .any: String(localized: "Any Rule")
        }
    }
}

extension SmartPlaylistRule.Field {
    public nonisolated var label: String {
        switch self {
        case .title: String(localized: "Title")
        case .artist: String(localized: "Artist")
        case .album: String(localized: "Album")
        case .albumArtist: String(localized: "Album Artist")
        case .genre: String(localized: "Genre")
        case .year: String(localized: "Year")
        case .rating: String(localized: "Rating")
        case .playCount: String(localized: "Plays")
        case .favorite: String(localized: "Favorite")
        case .dateAdded: String(localized: "Date Added")
        case .lastPlayed: String(localized: "Last Played")
        case .duration: String(localized: "Time")
        case .bitRate: String(localized: "Bit Rate")
        case .format: String(localized: "Format")
        }
    }

    public nonisolated func unit(for value: Int) -> String? {
        switch self {
        case .duration: value == 1 ? String(localized: "second") : String(localized: "seconds")
        case .rating: value == 1 ? String(localized: "star") : String(localized: "stars")
        case .bitRate: String(localized: "kbit/s")
        default: nil
        }
    }
}

extension SmartPlaylistRule.Operator {
    public nonisolated var label: String {
        switch self {
        case .contains: String(localized: "contains")
        case .doesNotContain: String(localized: "does not contain")
        case .equals: String(localized: "is")
        case .notEquals: String(localized: "is not")
        case .beginsWith: String(localized: "begins with")
        case .greaterThan: String(localized: "is greater than")
        case .lessThan: String(localized: "is less than")
        case .inRange: String(localized: "is in the range")
        case .inLast: String(localized: "is in the last")
        case .notInLast: String(localized: "is not in the last")
        case .before: String(localized: "is before")
        case .after: String(localized: "is after")
        case .isTrue: String(localized: "is true")
        case .isFalse: String(localized: "is false")
        }
    }

    public nonisolated static func dayUnit(for value: Int) -> String {
        value == 1 ? String(localized: "day") : String(localized: "days")
    }
}

extension TrackSortField {
    public nonisolated var smartPlaylistLabel: String {
        switch self {
        case .title: String(localized: "Title")
        case .artist: String(localized: "Artist")
        case .album: String(localized: "Album")
        case .albumArtist: String(localized: "Album Artist")
        case .genre: String(localized: "Genre")
        case .year: String(localized: "Year")
        case .trackNumber: String(localized: "Track #")
        case .duration: String(localized: "Time")
        case .rating: String(localized: "Rating")
        case .favorite: String(localized: "Favorite")
        case .playCount: String(localized: "Plays")
        case .dateAdded: String(localized: "Date Added")
        case .lastPlayed: String(localized: "Last Played")
        case .bitRate: String(localized: "Bit Rate")
        case .format: String(localized: "Format")
        case .size: String(localized: "Size")
        }
    }
}

