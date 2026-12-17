import Foundation

public enum SyncMode: Sendable, Hashable {
    case automatic
    case full
}

public struct SyncProgress: Sendable, Hashable {
    public enum Phase: Sendable, Hashable {
        case checking
        case artists
        case albums
        case tracks
        case playlists
        case favorites
        case cleaningUp
    }

    public var phase: Phase
    public var completed: Int
    public var total: Int?

    public init(phase: Phase, completed: Int = 0, total: Int? = nil) {
        self.phase = phase
        self.completed = completed
        self.total = total
    }

    public var fraction: Double? {
        guard let total, total > 0 else { return nil }
        return min(1, Double(completed) / Double(total))
    }
}

public typealias SyncProgressHandler = @Sendable (SyncProgress) -> Void

public struct SyncSummary: Sendable, Hashable {
    public struct Changes: Sendable, Hashable {
        public var added = 0
        public var updated = 0
        public var removed = 0

        public var isEmpty: Bool { added == 0 && updated == 0 && removed == 0 }

        static func + (lhs: Changes, rhs: Changes) -> Changes {
            Changes(added: lhs.added + rhs.added, updated: lhs.updated + rhs.updated, removed: lhs.removed + rhs.removed)
        }

        static func += (lhs: inout Changes, rhs: Changes) {
            lhs = lhs + rhs
        }
    }

    public var didSyncLibrary = false
    public var artists = Changes()
    public var albums = Changes()
    public var tracks = Changes()
    public var playlists = Changes()
    public var favoritesChanged = 0
    public var duration: Duration = .zero

    public var hasChanges: Bool {
        !artists.isEmpty || !albums.isEmpty || !tracks.isEmpty || !playlists.isEmpty || favoritesChanged > 0
    }
}

