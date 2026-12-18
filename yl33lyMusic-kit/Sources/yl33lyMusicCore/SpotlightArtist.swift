import Foundation
import LibraryStore

public nonisolated struct SpotlightArtist: Sendable, Identifiable, Hashable {
    public var id: String
    public var name: String
    public var songCount: Int
    public var playCount: Int
    public var albumCover: String?

    @concurrent
    public static func pick(from tracks: [TrackRow]) async -> [SpotlightArtist] {
        var artists: [String: SpotlightArtist] = [:]
        var coverPlays: [String: Int] = [:]
        for track in tracks where !track.isCompilation && !track.albumArtist.isEmpty {
            let key = track.albumArtistKey
            var artist = artists[key] ?? SpotlightArtist(id: key, name: track.albumArtist, songCount: 0, playCount: 0)
            artist.songCount += 1
            artist.playCount += track.playCount
            if let cover = track.coverArt, artist.albumCover == nil || track.playCount > coverPlays[key, default: -1] {
                artist.albumCover = cover
                coverPlays[key] = track.playCount
            }
            artists[key] = artist
        }
        return Array(
            artists.values
                .sorted { first, second in
                    if first.playCount != second.playCount { return first.playCount > second.playCount }
                    if first.songCount != second.songCount { return first.songCount > second.songCount }
                    return (first.name, first.id) < (second.name, second.id)
                }
                .prefix(limit)
        )
    }

    public func trackIDs(in tracks: [TrackRow]) -> [String] {
        tracks
            .filter { $0.albumArtistKey == id }
            .sorted(using: TrackSort(.album))
            .map(\.id)
    }

    private static let limit = 8
}
