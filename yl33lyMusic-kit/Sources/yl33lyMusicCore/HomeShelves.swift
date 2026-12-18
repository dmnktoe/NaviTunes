import Foundation
import LibraryStore

public nonisolated enum HomeShelves {
    @concurrent
    public static func recentlyAdded(_ albums: [AlbumRow]) async -> [AlbumRow] {
        Array(
            albums.filter { $0.dateAdded != nil }
                .sorted { ($0.dateAdded ?? .distantPast, $0.id) > ($1.dateAdded ?? .distantPast, $1.id) }
                .prefix(recentlyAddedLimit)
        )
    }

    @concurrent
    public static func recentlyPlayed(tracks: [TrackRow], albums: [AlbumRow], since start: Date?) async -> [AlbumRow] {
        let albumsByID = Dictionary(albums.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let recentTracks = tracks
            .filter { ($0.lastPlayed ?? .distantPast) > start ?? .distantPast }
            .sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }
        var seen = Set<String>()
        var result: [AlbumRow] = []
        for track in recentTracks {
            guard let id = track.albumID, seen.insert(id).inserted, let album = albumsByID[id] else { continue }
            result.append(album)
            if result.count == recentlyPlayedLimit { break }
        }
        return result
    }

    private static let recentlyAddedLimit = 20
    private static let recentlyPlayedLimit = 12
}
