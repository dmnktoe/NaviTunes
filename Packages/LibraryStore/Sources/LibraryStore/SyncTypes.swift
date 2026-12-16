import Foundation

public enum SyncMode: Sendable, Hashable {
    /// Gleicht die Mediathek nur ab, wenn der Server seit dem letzten Mal gescannt hat.
    /// Wiedergabelisten und Favoriten werden immer abgeglichen.
    case automatic
    /// Lädt die gesamte Mediathek neu, auch ohne Scan (holt z. B. Bewertungen und Zähler anderer Geräte).
    case full
}

/// Zwischenstand für eine Fortschrittsanzeige.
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

    /// Anteil von 0 bis 1, wenn die Gesamtzahl bekannt ist.
    public var fraction: Double? {
        guard let total, total > 0 else { return nil }
        return min(1, Double(completed) / Double(total))
    }
}

public typealias SyncProgressHandler = @Sendable (SyncProgress) -> Void

/// Was ein Abgleich verändert hat.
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

    /// `false`, wenn der Server seit dem letzten Abgleich nicht gescannt hat und die Mediathek übersprungen wurde.
    public var didSyncLibrary = false
    public var artists = Changes()
    public var albums = Changes()
    public var tracks = Changes()
    public var playlists = Changes()
    /// Anzahl der Einträge, deren Favoriten-Status sich geändert hat (nur beim schnellen Abgleich gezählt).
    public var favoritesChanged = 0
    public var duration: Duration = .zero

    public var hasChanges: Bool {
        !artists.isEmpty || !albums.isEmpty || !tracks.isEmpty || !playlists.isEmpty || favoritesChanged > 0
    }
}
