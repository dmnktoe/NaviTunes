import Foundation

public enum TrackMix {
    public static let limit = 50
    public static let yearWindow = 5

    public static func fromSuggestions(seedID: String, suggestionIDs: [String], knownIDs: Set<String>) -> [String] {
        var seen: Set<String> = [seedID]
        var result = [seedID]
        for id in suggestionIDs where knownIDs.contains(id) {
            guard result.count < limit else { break }
            if seen.insert(id).inserted { result.append(id) }
        }
        return result.count > 1 ? result : []
    }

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

    public static func local(seed: TrackRow, in tracks: [TrackRow]) -> [String] {
        var generator = SystemRandomNumberGenerator()
        return local(seed: seed, in: tracks, using: &generator)
    }
}

