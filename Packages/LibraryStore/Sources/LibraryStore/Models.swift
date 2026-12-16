import Foundation
import SwiftData

// The library is deliberately flat (no relationships between the models): a track carries its
// album and artist names, including sort keys, itself. That way the track list can be sorted and
// filtered by any column, as in iTunes, without resolving relationships, and the sync can write
// page by page.
//
// Numeric fields are never optional; `0` means "unknown", so they sort predictably.

/// A track in the library.
@Model
public final class LibraryTrack {
    #Index<LibraryTrack>(
        [\.albumID], [\.albumArtistID], [\.sortTitle], [\.artistSortName], [\.albumSortName], [\.genre]
    )

    @Attribute(.unique) public var id: String

    public var title: String = ""
    public var sortTitle: String = ""

    /// Artist of the track (differs from the album artist on compilations).
    public var artistName: String = ""
    public var artistID: String?
    public var artistSortName: String = ""

    public var albumName: String = ""
    public var albumID: String?
    public var albumSortName: String = ""

    public var albumArtistName: String = ""
    public var albumArtistID: String?
    public var albumArtistSortName: String = ""

    public var composer: String?
    public var trackNumber: Int = 0
    public var discNumber: Int = 0
    public var year: Int = 0

    /// First genre, for display and sorting.
    public var genre: String = ""
    /// All genres in the form `␟Rock␟Pop␟`, so the list can be filtered by a single genre.
    public var genresJoined: String = ""

    /// Cover ID of the album (one cover per album, not per track).
    public var coverArt: String?

    /// Seconds
    public var duration: Int = 0
    /// Bytes
    public var size: Int = 0
    public var suffix: String = ""
    public var contentType: String?
    /// kbit/s
    public var bitRate: Int = 0
    public var bitDepth: Int = 0
    /// Hz
    public var samplingRate: Int = 0
    public var channelCount: Int = 0
    public var path: String?

    public var playCount: Int = 0
    public var dateAdded: Date?
    public var lastPlayed: Date?
    public var starred: Date?
    /// 0 to 5 stars
    public var rating: Int = 0
    public var bpm: Int = 0
    public var comment: String?
    public var isCompilation: Bool = false

    public var trackGain: Double?
    public var albumGain: Double?
    public var trackPeak: Double?
    public var albumPeak: Double?

    /// Title, artist, album, album artist and genre in lowercase without accents, for instant search.
    public var searchText: String = ""

    public init(id: String) {
        self.id = id
    }

    public var isStarred: Bool { starred != nil }
    public var genres: [String] { GenreList.split(genresJoined) }
}

/// An album in the library.
@Model
public final class LibraryAlbum {
    #Index<LibraryAlbum>([\.artistID], [\.sortName], [\.artistSortName], [\.genre])

    @Attribute(.unique) public var id: String

    public var name: String = ""
    public var sortName: String = ""
    public var artistName: String = ""
    public var artistID: String?
    public var artistSortName: String = ""
    public var coverArt: String?
    public var songCount: Int = 0
    /// Seconds
    public var duration: Int = 0
    public var playCount: Int = 0
    public var year: Int = 0
    public var genre: String = ""
    public var genresJoined: String = ""
    public var dateAdded: Date?
    public var lastPlayed: Date?
    public var starred: Date?
    public var rating: Int = 0
    public var isCompilation: Bool = false
    public var searchText: String = ""

    public init(id: String) {
        self.id = id
    }

    public var isStarred: Bool { starred != nil }
    public var genres: [String] { GenreList.split(genresJoined) }
}

/// An album artist in the library.
@Model
public final class LibraryArtist {
    #Index<LibraryArtist>([\.sortName])

    @Attribute(.unique) public var id: String

    public var name: String = ""
    public var sortName: String = ""
    public var albumCount: Int = 0
    public var coverArt: String?
    public var starred: Date?
    public var rating: Int = 0
    public var searchText: String = ""

    public init(id: String) {
        self.id = id
    }

    public var isStarred: Bool { starred != nil }
}

/// A genre with the server's counts.
@Model
public final class LibraryGenre {
    @Attribute(.unique) public var name: String
    public var sortName: String = ""
    public var songCount: Int = 0
    public var albumCount: Int = 0

    public init(name: String) {
        self.name = name
    }
}

/// A playlist, including the order of its tracks.
@Model
public final class LibraryPlaylist {
    @Attribute(.unique) public var id: String

    public var name: String = ""
    public var sortName: String = ""
    public var comment: String?
    public var owner: String?
    public var isPublic: Bool = false
    /// Smart playlists and other users' playlists cannot be edited.
    public var isReadOnly: Bool = false
    public var songCount: Int = 0
    /// Seconds
    public var duration: Int = 0
    public var created: Date?
    public var changed: Date?
    public var coverArt: String?
    /// IDs of the tracks in playback order.
    public var trackIDs: [String] = []

    public init(id: String) {
        self.id = id
    }
}

/// Sync state and totals for the status bar. There is exactly one record.
@Model
public final class LibraryState {
    static let singletonKey = "state"

    @Attribute(.unique) public var key: String

    /// The server's `lastScan` at the time of the last full sync.
    public var lastScan: Date?
    public var lastFullSync: Date?
    public var lastSync: Date?
    public var serverVersion: String?
    /// Articles skipped when sorting ("The", "A" …), separated by spaces.
    public var ignoredArticles: String = ""

    public var artistCount: Int = 0
    public var albumCount: Int = 0
    public var trackCount: Int = 0
    /// Total duration of all tracks in seconds.
    public var totalDuration: Int = 0
    /// Total size of all tracks in bytes.
    public var totalSize: Int = 0

    // Breakdown by file format, as three lists of equal length (for the storage usage display).
    var formatNames: [String] = []
    var formatTrackCounts: [Int] = []
    var formatSizes: [Int] = []

    init() {
        key = Self.singletonKey
    }
}

/// How many tracks and bytes belong to a file format.
public struct FormatUsage: Sendable, Hashable, Identifiable {
    /// File extension in lowercase, e.g. `flac`.
    public var name: String
    public var trackCount: Int
    /// Bytes
    public var size: Int

    public var id: String { name }
}

extension LibraryState {
    /// Usage by file format, largest first.
    public var formats: [FormatUsage] {
        zip(formatNames, zip(formatTrackCounts, formatSizes))
            .map { FormatUsage(name: $0, trackCount: $1.0, size: $1.1) }
            .sorted { ($0.size, $1.name) > ($1.size, $0.name) }
    }
}

enum GenreList {
    static let separator: Character = "\u{1F}"

    static func join(_ genres: [String]) -> String {
        guard !genres.isEmpty else { return "" }
        return String(separator) + genres.joined(separator: String(separator)) + String(separator)
    }

    static func split(_ joined: String) -> [String] {
        joined.split(separator: separator).map(String.init)
    }

    /// Search pattern for "contains exactly this genre".
    static func needle(_ genre: String) -> String {
        String(separator) + genre + String(separator)
    }
}

extension LibraryTrack {
    /// Pattern for `genresJoined.contains(…)` to find the tracks of a genre.
    public static func genreFilter(_ genre: String) -> String { GenreList.needle(genre) }
}

extension LibraryAlbum {
    /// Pattern for `genresJoined.contains(…)` to find the albums of a genre.
    public static func genreFilter(_ genre: String) -> String { GenreList.needle(genre) }
}
