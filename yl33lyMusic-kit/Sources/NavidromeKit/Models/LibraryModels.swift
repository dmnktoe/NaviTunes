import Foundation

// MARK: - Artist

public struct Artist: Sendable, Hashable, Identifiable, Decodable {
    public let id: String
    public let name: String
    public let sortName: String?
    public let coverArt: String?
    public let albumCount: Int
    public let starred: Date?
    public let userRating: Int?
    public let musicBrainzID: String?
    public let roles: [String]

    public var isStarred: Bool { starred != nil }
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

public struct ArtistReference: Sendable, Hashable, Identifiable, Decodable {
    public let id: String
    public let name: String

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = try c.identifier("id") ?? ""
        name = try c.string("name") ?? ""
    }
}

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

public struct ArtistInfo: Sendable, Hashable, Decodable {
    public let biography: String?
    public let musicBrainzID: String?
    public let lastFmURL: URL?
    public let similarArtists: [ArtistReference]

    public init(biography: String?, musicBrainzID: String? = nil, lastFmURL: URL? = nil, similarArtists: [ArtistReference] = []) {
        self.biography = biography
        self.musicBrainzID = musicBrainzID
        self.lastFmURL = lastFmURL
        self.similarArtists = similarArtists
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        biography = try c.string("biography")
        musicBrainzID = try c.string("musicBrainzId").flatMap { $0.isEmpty ? nil : $0 }
        lastFmURL = try c.string("lastFmUrl").flatMap(URL.init(string:))
        similarArtists = try c.array("similarArtist", of: ArtistReference.self).filter { !$0.id.isEmpty }
    }

    public var plainBiography: String? {
        guard let biography else { return nil }
        var text = biography
        if let link = text.range(of: "<a ", options: .caseInsensitive) {
            text = String(text[..<link.lowerBound])
        }
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        for (entity, character) in Self.entities {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    private static let entities = [
        ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " "), ("&amp;", "&")
    ]
}

// MARK: - Album

public struct Album: Sendable, Hashable, Identifiable, Decodable {
    public let id: String
    public let name: String
    public let sortName: String?
    public let artist: String?
    public let artistID: String?
    public let artists: [ArtistReference]
    public let coverArt: String?
    public let songCount: Int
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

// MARK: - Song

public struct Song: Sendable, Hashable, Identifiable, Decodable {
    public let id: String
    public let title: String
    public let sortName: String?
    public let album: String?
    public let albumID: String?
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
    public let duration: Int
    public let size: Int64?
    public let suffix: String?
    public let contentType: String?
    public let bitRate: Int?
    public let bitDepth: Int?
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
    public let isrc: [String]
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
        isrc = try c.array("isrc", of: String.self).filter { !$0.isEmpty }
        replayGain = try c.decodeIfPresent(ReplayGain.self, forKey: "replayGain")?.nilIfEmpty
        isExplicit = try c.string("explicitStatus") == "explicit"
    }
}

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

// MARK: - Search and favorites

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

