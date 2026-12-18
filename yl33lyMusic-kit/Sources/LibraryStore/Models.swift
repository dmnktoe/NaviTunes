import Foundation
import SwiftData

@Model
public final class LibraryTrack {
    #Index<LibraryTrack>(
        [\.albumID], [\.albumArtistID], [\.sortTitle], [\.artistSortName], [\.albumSortName], [\.genre]
    )

    @Attribute(.unique) public var id: String

    public var title: String = ""
    public var sortTitle: String = ""

    public var artistName: String = ""
    public var artistID: String?
    public var artistSortName: String = ""
    public var artistCredits: String = ""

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

    public var genre: String = ""
    public var genresJoined: String = ""

    public var coverArt: String?

    public var duration: Int = 0
    public var size: Int = 0
    public var suffix: String = ""
    public var contentType: String?
    public var bitRate: Int = 0
    public var bitDepth: Int = 0
    public var samplingRate: Int = 0
    public var channelCount: Int = 0
    public var path: String?

    public var playCount: Int = 0
    public var dateAdded: Date?
    public var lastPlayed: Date?
    public var starred: Date?
    public var rating: Int = 0
    public var bpm: Int = 0
    public var comment: String?
    public var isrc: String = ""
    public var isCompilation: Bool = false

    public var trackGain: Double?
    public var albumGain: Double?
    public var trackPeak: Double?
    public var albumPeak: Double?

    public var searchText: String = ""

    public init(id: String) {
        self.id = id
    }

    public var isStarred: Bool { starred != nil }
    public var genres: [String] { GenreList.split(genresJoined) }
}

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

@Model
public final class LibraryPlaylist {
    @Attribute(.unique) public var id: String

    public var name: String = ""
    public var sortName: String = ""
    public var comment: String?
    public var owner: String?
    public var isPublic: Bool = false
    public var isReadOnly: Bool = false
    public var songCount: Int = 0
    public var duration: Int = 0
    public var created: Date?
    public var changed: Date?
    public var coverArt: String?
    public var trackIDs: [String] = []

    public init(id: String) {
        self.id = id
    }
}

@Model
public final class LibraryState {
    static let singletonKey = "state"

    @Attribute(.unique) public var key: String

    public var lastScan: Date?
    public var lastFullSync: Date?
    public var lastSync: Date?
    public var serverVersion: String?
    public var ignoredArticles: String = ""

    public var artistCount: Int = 0
    public var albumCount: Int = 0
    public var trackCount: Int = 0
    public var totalDuration: Int = 0
    public var totalSize: Int = 0

    var formatNames: [String] = []
    var formatTrackCounts: [Int] = []
    var formatSizes: [Int] = []

    init() {
        key = Self.singletonKey
    }
}

public struct FormatUsage: Sendable, Hashable, Identifiable {
    public var name: String
    public var trackCount: Int
    public var size: Int

    public var id: String { name }
}

extension LibraryState {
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

    static func needle(_ genre: String) -> String {
        String(separator) + genre + String(separator)
    }
}

extension LibraryTrack {
    public static func genreFilter(_ genre: String) -> String { GenreList.needle(genre) }
}

extension LibraryAlbum {
    public static func genreFilter(_ genre: String) -> String { GenreList.needle(genre) }
}

