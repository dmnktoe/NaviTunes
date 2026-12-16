import LibraryStore
import Observation

/// Lists that fill themselves from the library, like the smart playlists of iTunes.
public enum SmartList: String, CaseIterable, Identifiable, Hashable, Sendable {
    case favorites
    case recentlyAdded
    case recentlyPlayed
    case mostPlayed
    case topRated

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .favorites: String(localized: "Favorites")
        case .recentlyAdded: String(localized: "Recently Added")
        case .recentlyPlayed: String(localized: "Recently Played")
        case .mostPlayed: String(localized: "Most Played")
        case .topRated: String(localized: "Top Rated")
        }
    }

    public var systemImage: String {
        switch self {
        case .favorites: "heart"
        case .recentlyAdded: "plus.circle"
        case .recentlyPlayed: "clock.arrow.circlepath"
        case .mostPlayed: "chart.bar"
        case .topRated: "star"
        }
    }

    /// What the list shows when it is empty.
    public var emptyDescription: String {
        switch self {
        case .favorites: String(localized: "Mark songs with the heart and they appear here.")
        case .recentlyAdded: String(localized: "New songs on the server appear here after the next sync.")
        case .recentlyPlayed: String(localized: "Songs you listen to appear here.")
        case .mostPlayed: String(localized: "Once you have listened to songs, your 25 most played appear here.")
        case .topRated: String(localized: "Songs rated four or five stars appear here.")
        }
    }

    /// The list's tracks in their order. The rules live in `LibraryStore` (`BuiltInSmartListRules`).
    public nonisolated func trackIDs(in tracks: [TrackRow]) -> [String] {
        switch self {
        case .favorites: BuiltInSmartListRules.favorites(in: tracks)
        case .recentlyAdded: BuiltInSmartListRules.recentlyAdded(in: tracks)
        case .recentlyPlayed: BuiltInSmartListRules.recentlyPlayed(in: tracks)
        case .mostPlayed: BuiltInSmartListRules.mostPlayed(in: tracks)
        case .topRated: BuiltInSmartListRules.topRated(in: tracks)
        }
    }
}

/// The contents of all smart lists, recomputed when the library changes.
@Observable
public final class SmartLists {
    public private(set) var trackIDs: [SmartList: [String]] = [:]
    @ObservationIgnored private var revision = -1

    public init() {}

    public func count(_ list: SmartList) -> Int { trackIDs[list]?.count ?? 0 }

    public func update(from content: LibraryContent) async {
        guard content.isLoaded, content.revision != revision else { return }
        let revision = content.revision
        let result = await Self.compute(content.tracks)
        // A newer version arrived in the meantime; its computation is already running.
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
