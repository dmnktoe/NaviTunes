import Foundation

public struct SmartPlaylistFile: Sendable {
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

