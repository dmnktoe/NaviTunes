import Foundation

/// The track list for “Play Similar Songs”: the chosen track first, then what goes with it.
///
/// Navidrome only knows similar songs when an external agent (such as Last.fm) is configured. Without one
/// the mix comes from the library itself: the same genre from around the same time.
public enum TrackMix {
    /// Most tracks in a mix, the chosen one included.
    public static let limit = 50
    /// Years before and after the chosen track that still count as “around the same time”.
    public static let yearWindow = 5

    /// The server's suggestions that exist in the library, after the chosen track, without duplicates.
    /// Empty if no suggestion is usable.
    public static func fromSuggestions(seedID: String, suggestionIDs: [String], knownIDs: Set<String>) -> [String] {
        var seen: Set<String> = [seedID]
        var result = [seedID]
        for id in suggestionIDs where knownIDs.contains(id) {
            guard result.count < limit else { break }
            if seen.insert(id).inserted { result.append(id) }
        }
        return result.count > 1 ? result : []
    }

    /// A mix from the library: tracks that share the chosen track's genre and come from within
    /// `yearWindow` years of it, shuffled. Without a known year the genre alone decides; a track without a
    /// genre has no mix. Empty if nothing matches.
    public static func local(
        seed: TrackRow,
        in tracks: [TrackRow],
        using generator: inout some RandomNumberGenerator
    ) -> [String] {
        let genres = GenreList.split(seed.genresJoined)
        let needles = (genres.isEmpty && !seed.genre.isEmpty ? [seed.genre] : genres).map(GenreList.needle)
        guard !needles.isEmpty else { return [] }
        var candidates = tracks.filter { row in
            guard row.id != seed.id else { return false }
            if seed.year > 0, row.year == 0 || abs(row.year - seed.year) > yearWindow { return false }
            return needles.contains { row.genresJoined.contains($0) }
        }
        guard !candidates.isEmpty else { return [] }
        candidates.shuffle(using: &generator)
        return [seed.id] + candidates.prefix(limit - 1).map(\.id)
    }

    /// `local(seed:in:using:)` with the system's random numbers.
    public static func local(seed: TrackRow, in tracks: [TrackRow]) -> [String] {
        var generator = SystemRandomNumberGenerator()
        return local(seed: seed, in: tracks, using: &generator)
    }
}
