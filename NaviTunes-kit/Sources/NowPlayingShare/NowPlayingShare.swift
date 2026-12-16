import Foundation

public struct NowPlayingSnapshot: Codable, Sendable, Equatable {
    public var title: String
    public var artist: String
    public var isPlaying: Bool

    public init(title: String, artist: String, isPlaying: Bool) {
        self.title = title
        self.artist = artist
        self.isPlaying = isPlaying
    }
}

public enum NowPlayingShare {
    public static let appGroup = "group.dev.yl33ly.NaviTunes"

    private static let snapshotKey = "nowPlaying"
    private static let coverFileName = "NowPlayingCover"

    private static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }

    private static var coverURL: URL? {
        containerURL?.appending(path: coverFileName)
    }

    public static var isAvailable: Bool { containerURL != nil }

    public static func read() -> NowPlayingSnapshot? {
        guard isAvailable, let data = UserDefaults(suiteName: appGroup)?.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(NowPlayingSnapshot.self, from: data)
    }

    public static func readCover() -> Data? {
        guard let coverURL else { return nil }
        return try? Data(contentsOf: coverURL)
    }

    public static func write(_ snapshot: NowPlayingSnapshot?) {
        guard isAvailable, let defaults = UserDefaults(suiteName: appGroup) else { return }
        if let snapshot, let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: snapshotKey)
        } else {
            defaults.removeObject(forKey: snapshotKey)
        }
    }

    public static func writeCover(_ data: Data?) {
        guard let coverURL else { return }
        if let data {
            try? data.write(to: coverURL, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: coverURL)
        }
    }
}

