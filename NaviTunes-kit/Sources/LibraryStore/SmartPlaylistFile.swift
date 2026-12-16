import Foundation

/// Where the smart playlists a person defined are kept: a small JSON file next to the server's mirror.
///
/// The lists exist only on this device; the server does not know them. They belong to one server and
/// user like the mirror, and go away with it when the local data is deleted.
public struct SmartPlaylistFile: Sendable {
    /// Format of the file; raise it when the stored shape changes incompatibly.
    public static let version = 1

    public let url: URL

    public init(location: LibraryLocation) {
        self.init(url: location.supportDirectory.appending(path: "smart-playlists.json"))
    }

    public init(url: URL) {
        self.url = url
    }

    private struct Contents: Codable {
        var version: Int
        var playlists: [SmartPlaylistDefinition]
    }

    /// The stored lists; none if there is no file yet.
    ///
    /// A file that cannot be read (written by a newer version, or damaged) is set aside next to the
    /// original instead of being overwritten by the next save.
    public func load() -> [SmartPlaylistDefinition] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        if let contents = try? JSONDecoder().decode(Contents.self, from: data), contents.version <= Self.version {
            return contents.playlists
        }
        let aside = url.deletingLastPathComponent()
            .appending(path: url.deletingPathExtension().lastPathComponent + ".unreadable.json")
        try? FileManager.default.removeItem(at: aside)
        try? FileManager.default.moveItem(at: url, to: aside)
        return []
    }

    public func save(_ playlists: [SmartPlaylistDefinition]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(Contents(version: Self.version, playlists: playlists)).write(to: url, options: .atomic)
    }
}
