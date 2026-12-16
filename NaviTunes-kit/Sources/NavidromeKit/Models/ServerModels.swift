import Foundation

// MARK: - Server

/// Information that comes with every response.
public struct ServerInfo: Sendable, Hashable, Decodable {
    /// Supported Subsonic API version, for example `1.16.1`.
    public let apiVersion: String
    /// `navidrome` for a Navidrome server.
    public let type: String?
    public let serverVersion: String?
    public let isOpenSubsonic: Bool

    public var isNavidrome: Bool { type?.lowercased() == "navidrome" }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        apiVersion = try c.string("version") ?? ""
        type = try c.string("type")
        serverVersion = try c.string("serverVersion")
        isOpenSubsonic = try c.bool("openSubsonic") ?? false
    }
}

public struct OpenSubsonicExtension: Sendable, Hashable, Decodable {
    public let name: String
    public let versions: [Int]
}

extension Sequence where Element == OpenSubsonicExtension {
    public func supports(_ name: String, version: Int = 1) -> Bool {
        contains { $0.name == name && $0.versions.contains(version) }
    }
}

public struct MusicFolder: Sendable, Hashable, Identifiable, Decodable {
    public let id: String
    public let name: String

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = try c.identifier("id") ?? ""
        name = try c.string("name") ?? ""
    }
}

public struct ScanStatus: Sendable, Hashable, Decodable {
    public let isScanning: Bool
    /// Number of songs scanned so far.
    public let count: Int
    public let folderCount: Int?
    /// Time of the last completed scan. If it changes, the library has changed.
    public let lastScan: Date?

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        isScanning = try c.bool("scanning") ?? false
        count = try c.int("count") ?? 0
        folderCount = try c.int("folderCount")
        lastScan = try c.date("lastScan")
    }
}

// MARK: - Playlists

public struct Playlist: Sendable, Hashable, Identifiable, Decodable {
    public let id: String
    public let name: String
    public let comment: String?
    public let owner: String?
    public let isPublic: Bool
    /// Navidrome: `true` for smart playlists and other users' playlists.
    public let isReadOnly: Bool
    public let songCount: Int
    /// Total duration in seconds.
    public let duration: Int
    public let created: Date?
    public let changed: Date?
    public let coverArt: String?

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = try c.decode(String.self, forKey: "id")
        name = try c.string("name") ?? ""
        comment = try c.string("comment")
        owner = try c.string("owner")
        isPublic = try c.bool("public") ?? false
        isReadOnly = try c.bool("readonly") ?? false
        songCount = try c.int("songCount") ?? 0
        duration = try c.int("duration") ?? 0
        created = try c.date("created")
        changed = try c.date("changed")
        coverArt = try c.string("coverArt")
    }
}

public struct PlaylistDetail: Sendable, Hashable, Decodable {
    public let playlist: Playlist
    public let songs: [Song]

    public init(from decoder: any Decoder) throws {
        playlist = try Playlist(from: decoder)
        songs = try decoder.container(keyedBy: AnyKey.self).array("entry")
    }
}

// MARK: - Play queue

/// Play queue stored on the server, to continue listening on another device.
public struct PlayQueue: Sendable, Hashable, Decodable {
    public let songs: [Song]
    /// ID of the current song.
    public let currentSongID: String?
    /// Position in the current song in milliseconds.
    public let positionMilliseconds: Int
    public let changed: Date?
    /// Name of the app that last saved the queue.
    public let changedBy: String?

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        songs = try c.array("entry")
        currentSongID = try c.identifier("current")
        positionMilliseconds = try c.int("position") ?? 0
        changed = try c.date("changed")
        changedBy = try c.string("changedBy")
    }
}

// MARK: - Lyrics

public struct StructuredLyrics: Sendable, Hashable, Decodable {
    public struct Line: Sendable, Hashable, Decodable {
        /// Start time in milliseconds, only for synced lyrics.
        public let start: Int?
        public let value: String
    }

    public let language: String
    public let isSynced: Bool
    /// Offset in milliseconds to apply to all lines.
    public let offset: Int
    public let displayArtist: String?
    public let displayTitle: String?
    public let lines: [Line]

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        language = try c.string("lang") ?? "und"
        isSynced = try c.bool("synced") ?? false
        offset = try c.int("offset") ?? 0
        displayArtist = try c.string("displayArtist")
        displayTitle = try c.string("displayTitle")
        lines = try c.array("line")
    }
}

// MARK: - Internet radio

public struct InternetRadioStation: Sendable, Hashable, Identifiable, Decodable {
    public let id: String
    public let name: String
    public let streamURL: URL?
    public let homePageURL: URL?

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)
        id = try c.decode(String.self, forKey: "id")
        name = try c.string("name") ?? ""
        streamURL = try c.string("streamUrl").flatMap(URL.init(string:))
        homePageURL = try c.string("homePageUrl").flatMap(URL.init(string:))
    }
}
