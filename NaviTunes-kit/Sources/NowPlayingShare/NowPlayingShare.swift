import Foundation

public struct NowPlayingSnapshot: Codable, Sendable, Equatable {
    public var trackID: String
    public var albumID: String?
    public var title: String
    public var artist: String
    public var isPlaying: Bool
    public var cover: String?
    public var tint: WidgetTint?
    public var isLive: Bool

    public init(
        trackID: String, albumID: String?, title: String, artist: String, isPlaying: Bool,
        cover: String? = nil, tint: WidgetTint? = nil, isLive: Bool = false
    ) {
        self.trackID = trackID
        self.albumID = albumID
        self.title = title
        self.artist = artist
        self.isPlaying = isPlaying
        self.cover = cover
        self.tint = tint
        self.isLive = isLive
    }
}

public struct WidgetItem: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var title: String
    public var subtitle: String
    public var cover: String?
    public var playCount: Int?

    public init(id: String, title: String, subtitle: String, cover: String? = nil, playCount: Int? = nil) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.cover = cover
        self.playCount = playCount
    }
}

public struct WidgetShelf: Codable, Sendable, Equatable {
    public var recentlyPlayed: [WidgetItem]
    public var mostPlayed: [WidgetItem]

    public init(recentlyPlayed: [WidgetItem] = [], mostPlayed: [WidgetItem] = []) {
        self.recentlyPlayed = recentlyPlayed
        self.mostPlayed = mostPlayed
    }

    public static let recentlyPlayedLimit = 4
    public static let mostPlayedLimit = 6
}

public enum WidgetCoverSize: Int, Sendable, CaseIterable {
    case artwork = 360
    case thumbnail = 150
}

public enum NowPlayingShare {
    public static let appGroup = "group.dev.yl33ly.NaviTunes"

    public enum Kind {
        public static let nowPlaying = "NowPlaying"
        public static let mostPlayed = "MostPlayed"
    }

    private static let snapshotKey = "nowPlaying"
    private static let shelfKey = "widgetShelf"
    private static let coversFolder = "WidgetCovers"
    private static let legacyCoverFile = "NowPlayingCover"

    private static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }

    private static var coversURL: URL? {
        containerURL?.appending(path: coversFolder, directoryHint: .isDirectory)
    }

    private static var defaults: UserDefaults? {
        isAvailable ? UserDefaults(suiteName: appGroup) : nil
    }

    public static var isAvailable: Bool { containerURL != nil }

    // MARK: - Snapshot and Shelf

    public static func read() -> NowPlayingSnapshot? {
        decode(NowPlayingSnapshot.self, key: snapshotKey)
    }

    public static func write(_ snapshot: NowPlayingSnapshot?) {
        encode(snapshot, key: snapshotKey)
    }

    public static func readShelf() -> WidgetShelf? {
        decode(WidgetShelf.self, key: shelfKey)
    }

    public static func write(_ shelf: WidgetShelf?) {
        encode(shelf, key: shelfKey)
    }

    private static func decode<Value: Decodable>(_ type: Value.Type, key: String) -> Value? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func encode(_ value: (some Encodable)?, key: String) {
        guard let defaults else { return }
        if let value, let data = try? JSONEncoder().encode(value) {
            defaults.set(data, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    // MARK: - Covers

    public static func coverKey(id: String, size: WidgetCoverSize) -> String {
        let safe = String(id.map { $0.isLetter || $0.isNumber ? $0 : "_" })
        return "\(safe)-\(size.rawValue)"
    }

    private static func coverURL(_ key: String) -> URL? {
        coversURL?.appending(path: key + ".jpg")
    }

    public static func hasCover(_ key: String) -> Bool {
        guard let url = coverURL(key) else { return false }
        return FileManager.default.fileExists(atPath: url.path)
    }

    public static func readCover(_ key: String) -> Data? {
        guard let url = coverURL(key) else { return nil }
        return try? Data(contentsOf: url)
    }

    public static func writeCover(_ data: Data, key: String) {
        guard let coversURL, let url = coverURL(key) else { return }
        try? FileManager.default.createDirectory(at: coversURL, withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    public static func pruneCovers(keeping keys: Set<String>) {
        guard let containerURL, let coversURL else { return }
        try? FileManager.default.removeItem(at: containerURL.appending(path: legacyCoverFile))
        let files = (try? FileManager.default.contentsOfDirectory(at: coversURL, includingPropertiesForKeys: nil)) ?? []
        for file in files where !keys.contains(file.deletingPathExtension().lastPathComponent) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
