import Foundation

/// The current song as the app shares it with its widget.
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

/// Where the app leaves the current song for the widget extension: a snapshot in the App Group's
/// `UserDefaults` and the cover as a small file in the group's container.
///
/// The App Group needs a development team and the matching entitlement in both targets. Without it
/// there is no container: `isAvailable` is `false`, writing does nothing and reading finds nothing.
public enum NowPlayingShare {
    /// The App Group of the app and the widget extension. The entitlements files name it too.
    public static let appGroup = "group.local.navitunes.NaviTunes"

    private static let snapshotKey = "nowPlaying"
    private static let coverFileName = "NowPlayingCover"

    private static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }

    private static var coverURL: URL? {
        containerURL?.appending(path: coverFileName)
    }

    /// The App Group is set up, so there is somewhere to write to.
    public static var isAvailable: Bool { containerURL != nil }

    public static func read() -> NowPlayingSnapshot? {
        guard isAvailable, let data = UserDefaults(suiteName: appGroup)?.data(forKey: snapshotKey) else { return nil }
        return try? JSONDecoder().decode(NowPlayingSnapshot.self, from: data)
    }

    /// Image data of the cover (as the server delivers it), if there is one.
    public static func readCover() -> Data? {
        guard let coverURL else { return nil }
        return try? Data(contentsOf: coverURL)
    }

    /// Saves the snapshot; `nil` removes it (nothing playing, signed out).
    public static func write(_ snapshot: NowPlayingSnapshot?) {
        guard isAvailable, let defaults = UserDefaults(suiteName: appGroup) else { return }
        if let snapshot, let data = try? JSONEncoder().encode(snapshot) {
            defaults.set(data, forKey: snapshotKey)
        } else {
            defaults.removeObject(forKey: snapshotKey)
        }
    }

    /// Saves the cover; `nil` removes it.
    public static func writeCover(_ data: Data?) {
        guard let coverURL else { return }
        if let data {
            try? data.write(to: coverURL, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: coverURL)
        }
    }
}
