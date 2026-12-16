import Foundation

// MARK: - Interpret

public struct Artist: Sendable, Hashable, Identifiable, Decodable {
    public let id: String
    public let name: String
    public let sortName: String?
    public let coverArt: String?
    public let albumCount: Int
    public let starred: Date?
    public let userRating: Int?
    public let musicBrainzID: String?
    /// Navidrome: `albumartist`, `artist`, `composer`, …
    public let roles: [String]

    public var isStarred: Bool { starred != nil }
    /// `true`, wenn der Interpret eigene Alben hat (und nicht nur als Mitwirkender auftaucht).
    public var isAlbumArtist: Bool { roles.isEmpty || roles.contains("albumartist") }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = try c.decode(String.self, forKey: "id")
        name = try c.string("name") ?? ""
        sortName = try c.string("sortName")
        coverArt = try c.string("coverArt")
        albumCount = try c.int("albumCount") ?? 0
        starred = try c.date("starred")
        userRating = try c.positiveInt("userRating")
        musicBrainzID = try c.string("musicBrainzId")
        roles = try c.array("roles")
    }
}

/// Verweis auf einen Interpreten innerhalb eines Albums oder Titels.
public struct ArtistReference: Sendable, Hashable, Identifiable, Decodable {
    public let id: String
    public let name: String

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = try c.identifier("id") ?? ""
        name = try c.string("name") ?? ""
    }
}

/// Ergebnis von `getArtists`: Interpreten, vom Server nach Anfangsbuchstaben gruppiert.
public struct ArtistIndex: Sendable, Hashable, Decodable {
    public struct Section: Sendable, Hashable, Decodable {
        public let name: String
        public let artists: [Artist]

        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: AnyKey.self)
            name = try c.string("name") ?? ""
            artists = try c.array("artist")
        }
    }

    /// Artikel, die der Server beim Sortieren ignoriert („The El La …“).
    public let ignoredArticles: [String]
    public let sections: [Section]

    public var artists: [Artist] { sections.flatMap(\.artists) }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        ignoredArticles = (try c.string("ignoredArticles") ?? "").split(separator: " ").map(String.init)
        sections = try c.array("index")
    }
}

public struct ArtistDetail: Sendable, Hashable, Decodable {
    public let artist: Artist
    public let albums: [Album]

    public init(from decoder: any Decoder) throws {
        artist = try Artist(from: decoder)
        albums = try decoder.container(keyedBy: AnyKey.self).array("album")
    }
}

// MARK: - Album

public struct Album: Sendable, Hashable, Identifiable, Decodable {
    public let id: String
    public let name: String
    public let sortName: String?
    /// Anzeigename des Albuminterpreten.
    public let artist: String?
    public let artistID: String?
    public let artists: [ArtistReference]
    public let coverArt: String?
    public let songCount: Int
    /// Gesamtdauer in Sekunden.
    public let duration: Int
    public let playCount: Int
    public let year: Int?
    public let genres: [String]
    public let created: Date?
    public let starred: Date?
    public let played: Date?
    public let userRating: Int?
    public let isCompilation: Bool
    public let musicBrainzID: String?
    public let originalReleaseDate: PartialDate?
    public let releaseDate: PartialDate?
    public let discTitles: [DiscTitle]
    public let recordLabels: [String]
    public let releaseTypes: [String]
    /// Zusatz wie „Deluxe Edition“.
    public let version: String?

    public var isStarred: Bool { starred != nil }
    public var genre: String? { genres.first }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = try c.decode(String.self, forKey: "id")
        name = try c.string("name") ?? c.string("title") ?? c.string("album") ?? ""
        sortName = try c.string("sortName")
        artist = try c.string("displayArtist") ?? c.string("artist")
        artistID = try c.string("artistId")
        artists = try c.array("artists")
        coverArt = try c.string("coverArt")
        songCount = try c.int("songCount") ?? 0
        duration = try c.int("duration") ?? 0
        playCount = try c.int("playCount") ?? 0
        year = try c.positiveInt("year")
        genres = try Self.genres(from: c)
        created = try c.date("created")
        starred = try c.date("starred")
        played = try c.date("played")
        userRating = try c.positiveInt("userRating")
        isCompilation = try c.bool("isCompilation") ?? false
        musicBrainzID = try c.string("musicBrainzId")
        originalReleaseDate = try c.decodeIfPresent(PartialDate.self, forKey: "originalReleaseDate")?.nilIfEmpty
        releaseDate = try c.decodeIfPresent(PartialDate.self, forKey: "releaseDate")?.nilIfEmpty
        discTitles = try c.array("discTitles")
        recordLabels = try c.array("recordLabels", of: NamedItem.self).map(\.name)
        releaseTypes = try c.array("releaseTypes")
        version = try c.string("version")
    }

    /// OpenSubsonic liefert `genres: [{name}]`, ältere Server nur `genre`.
    static func genres(from c: KeyedDecodingContainer<AnyKey>) throws -> [String] {
        let list = try c.array("genres", of: NamedItem.self).map(\.name).filter { !$0.isEmpty }
        if !list.isEmpty { return list }
        return try c.string("genre").map { [$0] } ?? []
    }
}

public struct AlbumDetail: Sendable, Hashable, Decodable {
    public let album: Album
    public let songs: [Song]

    public init(from decoder: any Decoder) throws {
        album = try Album(from: decoder)
        songs = try decoder.container(keyedBy: AnyKey.self).array("song")
    }
}

/// Datum, von dem möglicherweise nur das Jahr bekannt ist.
public struct PartialDate: Sendable, Hashable, Decodable {
    public let year: Int?
    public let month: Int?
    public let day: Int?

    var nilIfEmpty: PartialDate? { year == nil && month == nil && day == nil ? nil : self }
}

public struct DiscTitle: Sendable, Hashable, Decodable {
    public let disc: Int
    public let title: String
}

struct NamedItem: Decodable {
    let name: String
}

// MARK: - Titel

public struct Song: Sendable, Hashable, Identifiable, Decodable {
    public let id: String
    public let title: String
    public let sortName: String?
    public let album: String?
    public let albumID: String?
    /// Anzeigename des Interpreten.
    public let artist: String?
    public let artistID: String?
    public let artists: [ArtistReference]
    public let albumArtist: String?
    public let albumArtists: [ArtistReference]
    public let composer: String?
    public let track: Int?
    public let discNumber: Int?
    public let year: Int?
    public let genres: [String]
    public let coverArt: String?
    /// Dauer in Sekunden.
    public let duration: Int
    /// Dateigröße in Bytes.
    public let size: Int64?
    public let suffix: String?
    public let contentType: String?
    /// kbit/s
    public let bitRate: Int?
    public let bitDepth: Int?
    /// Hz
    public let samplingRate: Int?
    public let channelCount: Int?
    public let path: String?
    public let playCount: Int
    public let created: Date?
    public let starred: Date?
    public let played: Date?
    public let userRating: Int?
    public let bpm: Int?
    public let comment: String?
    public let musicBrainzID: String?
    public let replayGain: ReplayGain?
    public let isExplicit: Bool

    public var isStarred: Bool { starred != nil }
    public var genre: String? { genres.first }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = try c.decode(String.self, forKey: "id")
        title = try c.string("title") ?? ""
        sortName = try c.string("sortName")
        album = try c.string("album")
        albumID = try c.string("albumId")
        artist = try c.string("displayArtist") ?? c.string("artist")
        artistID = try c.string("artistId")
        artists = try c.array("artists")
        albumArtist = try c.string("displayAlbumArtist")
        albumArtists = try c.array("albumArtists")
        composer = try c.string("displayComposer")
        track = try c.positiveInt("track")
        discNumber = try c.positiveInt("discNumber")
        year = try c.positiveInt("year")
        genres = try Album.genres(from: c)
        coverArt = try c.string("coverArt")
        duration = try c.int("duration") ?? 0
        size = try c.decodeIfPresent(Int64.self, forKey: "size")
        suffix = try c.string("suffix")
        contentType = try c.string("contentType")
        bitRate = try c.positiveInt("bitRate")
        bitDepth = try c.positiveInt("bitDepth")
        samplingRate = try c.positiveInt("samplingRate")
        channelCount = try c.positiveInt("channelCount")
        path = try c.string("path")
        playCount = try c.int("playCount") ?? 0
        created = try c.date("created")
        starred = try c.date("starred")
        played = try c.date("played")
        userRating = try c.positiveInt("userRating")
        bpm = try c.positiveInt("bpm")
        comment = try c.string("comment")
        musicBrainzID = try c.string("musicBrainzId")
        replayGain = try c.decodeIfPresent(ReplayGain.self, forKey: "replayGain")?.nilIfEmpty
        isExplicit = try c.string("explicitStatus") == "explicit"
    }
}

/// Lautstärkeanpassung in dB und Spitzenpegel (1.0 = Vollaussteuerung).
public struct ReplayGain: Sendable, Hashable, Decodable {
    public let trackGain: Double?
    public let albumGain: Double?
    public let trackPeak: Double?
    public let albumPeak: Double?
    public let baseGain: Double?
    public let fallbackGain: Double?

    var nilIfEmpty: ReplayGain? {
        trackGain == nil && albumGain == nil && trackPeak == nil && albumPeak == nil
            && baseGain == nil && fallbackGain == nil ? nil : self
    }
}

// MARK: - Genre

public struct Genre: Sendable, Hashable, Identifiable, Decodable {
    public let name: String
    public let songCount: Int
    public let albumCount: Int

    public var id: String { name }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        name = try c.string("value") ?? ""
        songCount = try c.int("songCount") ?? 0
        albumCount = try c.int("albumCount") ?? 0
    }
}

// MARK: - Suche und Favoriten

/// Ergebnis von `search3` und `getStarred2`.
public struct SearchResult: Sendable, Hashable, Decodable {
    public let artists: [Artist]
    public let albums: [Album]
    public let songs: [Song]

    public static let empty = SearchResult(artists: [], albums: [], songs: [])

    public var isEmpty: Bool { artists.isEmpty && albums.isEmpty && songs.isEmpty }

    init(artists: [Artist], albums: [Album], songs: [Song]) {
        self.artists = artists
        self.albums = albums
        self.songs = songs
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        artists = try c.array("artist")
        albums = try c.array("album")
        songs = try c.array("song")
    }
}

/// Sortierung bzw. Filter für `getAlbumList2`.
public enum AlbumListType: Sendable, Hashable {
    case random
    case newest
    case highestRated
    case mostPlayed
    case recentlyPlayed
    case alphabeticalByName
    case alphabeticalByArtist
    case starred
    case byYear(from: Int, to: Int)
    case byGenre(String)

    var apiName: String {
        switch self {
        case .random: "random"
        case .newest: "newest"
        case .highestRated: "highest"
        case .mostPlayed: "frequent"
        case .recentlyPlayed: "recent"
        case .alphabeticalByName: "alphabeticalByName"
        case .alphabeticalByArtist: "alphabeticalByArtist"
        case .starred: "starred"
        case .byYear: "byYear"
        case .byGenre: "byGenre"
        }
    }
}
