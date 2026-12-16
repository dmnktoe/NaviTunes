import Foundation

/// Tracks that are probably the same recording: the same title and artist (ignoring case and
/// accents) and nearly the same length.
public enum Duplicates {
    /// Tracks that look like copies of each other, best quality first.
    public struct Group: Sendable, Hashable, Identifiable {
        /// ID of the group's first track.
        public var id: String
        public var tracks: [TrackRow]

        public init(id: String, tracks: [TrackRow]) {
            self.id = id
            self.tracks = tracks
        }

        public var title: String { tracks.first?.title ?? "" }
        public var artist: String { tracks.first?.artist ?? "" }
    }

    /// Groups of at least two tracks. Within a group every duration lies within `tolerance` seconds of
    /// the shortest one, so a chain of slightly longer versions doesn't end up in one group.
    /// - Parameter sameAlbumOnly: Only tracks on the same album count as copies (for example a song
    ///   that was added twice), not the same song on a single and on a compilation.
    public static func groups(in tracks: [TrackRow], sameAlbumOnly: Bool = false, tolerance: Int = 2) -> [Group] {
        var buckets: [String: [TrackRow]] = [:]
        for track in tracks {
            let title = SortKey.fold(track.title)
            guard !title.isEmpty else { continue }
            var key = SortKey.fold(track.artist) + "\u{1F}" + title
            if sameAlbumOnly {
                key += "\u{1F}" + (track.albumID ?? "name:" + SortKey.fold(track.album))
            }
            buckets[key, default: []].append(track)
        }

        var groups: [Group] = []
        for bucket in buckets.values where bucket.count > 1 {
            let byLength = bucket.sorted { ($0.duration, $0.id) < ($1.duration, $1.id) }
            var current: [TrackRow] = []
            for track in byLength {
                if let first = current.first, track.duration - first.duration > tolerance {
                    if current.count > 1 { groups.append(group(current)) }
                    current = []
                }
                current.append(track)
            }
            if current.count > 1 { groups.append(group(current)) }
        }
        return groups.sorted { lhs, rhs in
            let left = lhs.tracks[0]
            let right = rhs.tracks[0]
            return (left.artistSort, left.sortTitle, left.id) < (right.artistSort, right.sortTitle, right.id)
        }
    }

    /// Higher bit rate and larger file first: usually the copy worth keeping.
    private static func group(_ tracks: [TrackRow]) -> Group {
        let sorted = tracks.sorted { lhs, rhs in
            if lhs.bitRate != rhs.bitRate { return lhs.bitRate > rhs.bitRate }
            if lhs.size != rhs.size { return lhs.size > rhs.size }
            return lhs.id < rhs.id
        }
        return Group(id: sorted[0].id, tracks: sorted)
    }
}
