import Foundation
import LibraryStore

public nonisolated struct DailyMix: Sendable, Equatable {
    public var trackIDs: [String] = []
    public var coverIDs: [String] = []
    public var genres: [String] = []
    public var favoriteCount = 0
    public var duration = 0

    public init() {}

    public var title: String {
        genres.isEmpty ? String(localized: "Your Daily Mix") : genres.formatted(.list(type: .and))
    }

    public static let size = 25
    public static let favoriteShare = 10

    @concurrent
    public static func make(from tracks: [TrackRow], on date: Date = .now) async -> DailyMix {
        var generator = DayGenerator(day: Calendar.current.ordinality(of: .day, in: .era, for: date) ?? 0)
        return make(from: tracks, on: date, using: &generator)
    }

    public static func make(
        from tracks: [TrackRow], on date: Date = .now, using generator: inout some RandomNumberGenerator
    ) -> DailyMix {
        let library = tracks.filter(isMixable).sorted { $0.id < $1.id }
        let seeds = seeds(in: library)
        guard !seeds.isEmpty else { return DailyMix() }

        var weights: [String: Int] = [:]
        for seed in seeds {
            for genre in genres(of: seed) { weights[genre, default: 0] += 1 }
        }
        let focus = focus(weights, using: &generator)
        let wanted = Set(focus)
        let seedIDs = Set(seeds.map(\.id))
        let seedArtists = Set(seeds.map(artist(of:)))
        let similar = library.filter { !seedIDs.contains($0.id) && !wanted.isDisjoint(with: genres(of: $0)) }
        let restingSince = date.addingTimeInterval(-restDays * secondsPerDay)

        let favorites = weightedShuffle(seeds, using: &generator) { track in
            var weight = 1.0
            if !wanted.isDisjoint(with: genres(of: track)) { weight *= focusBoost }
            if let played = track.lastPlayed, played > restingSince { weight *= restPenalty }
            return weight
        }
        let discoveries = weightedShuffle(similar, using: &generator) { track in
            var weight = 1.0
            if seedArtists.contains(artist(of: track)) { weight *= familiarBoost }
            if track.playCount == 0 { weight *= unplayedBoost }
            if track.rating == likedRating { weight *= likedBoost }
            if let played = track.lastPlayed, played > restingSince { weight *= restPenalty }
            return weight
        }
        var draw = Draw()
        draw.take(favorites, upTo: favoriteShare, artistCap: artistCap)
        draw.take(discoveries, upTo: size, artistCap: artistCap)
        draw.take(favorites, upTo: size, artistCap: artistCap)
        draw.take(discoveries, upTo: size, artistCap: .max)
        draw.take(favorites, upTo: size, artistCap: .max)

        let ordered = spread(draw.picked.shuffled(using: &generator))
        var mix = DailyMix()
        mix.trackIDs = ordered.map(\.id)
        mix.favoriteCount = ordered.count(where: { seedIDs.contains($0.id) })
        mix.duration = ordered.reduce(0) { $0 + $1.duration }
        var seenCovers = Set<String>()
        for row in ordered {
            guard let cover = row.coverArt, seenCovers.insert(cover).inserted else { continue }
            mix.coverIDs.append(cover)
            if mix.coverIDs.count == coverLimit { break }
        }
        let mixGenres = Set(ordered.flatMap(genres(of:)))
        mix.genres = Array(focus.filter(mixGenres.contains).prefix(titleGenres))
        return mix
    }

    private nonisolated struct Draw {
        var picked: [TrackRow] = []
        var ids: Set<String> = []
        var perArtist: [String: Int] = [:]

        mutating func take(_ pool: [TrackRow], upTo total: Int, artistCap: Int) {
            for track in pool where picked.count < total {
                let artist = DailyMix.artist(of: track)
                guard !ids.contains(track.id), perArtist[artist, default: 0] < artistCap else { continue }
                picked.append(track)
                ids.insert(track.id)
                perArtist[artist, default: 0] += 1
            }
        }
    }

    private static func isMixable(_ track: TrackRow) -> Bool {
        let isDisliked = track.rating > 0 && track.rating < dislikedBelow
        let isInterlude = track.duration > 0 && track.duration < shortest
        return !isDisliked && !isInterlude
    }

    private static func seeds(in library: [TrackRow]) -> [TrackRow] {
        let loved = library.filter { $0.isStarred || $0.rating >= lovedRating }
        if !loved.isEmpty { return loved }
        return Array(
            library.filter { $0.playCount > 0 }
                .sorted { first, second in
                    if first.playCount != second.playCount { return first.playCount > second.playCount }
                    return first.id < second.id
                }
                .prefix(fallbackSeeds)
        )
    }

    private static func focus(_ weights: [String: Int], using generator: inout some RandomNumberGenerator) -> [String] {
        var pool = weights.sorted { first, second in
            if first.value != second.value { return first.value > second.value }
            return first.key < second.key
        }
        var picked: [String] = []
        while picked.count < genreLimit, !pool.isEmpty {
            let total = pool.reduce(0.0) { $0 + Double($1.value).squareRoot() }
            var target = Double.random(in: 0..<total, using: &generator)
            let index = pool.firstIndex { entry in
                target -= Double(entry.value).squareRoot()
                return target < 0
            } ?? pool.count - 1
            picked.append(pool.remove(at: index).key)
        }
        return picked
    }

    private static func weightedShuffle(
        _ rows: [TrackRow], using generator: inout some RandomNumberGenerator, weight: (TrackRow) -> Double
    ) -> [TrackRow] {
        var keyed: [(row: TrackRow, key: Double)] = []
        keyed.reserveCapacity(rows.count)
        for row in rows {
            let draw = Double.random(in: Double.leastNonzeroMagnitude..<1, using: &generator)
            keyed.append((row, log(draw) / weight(row)))
        }
        return keyed.sorted { $0.key > $1.key }.map(\.row)
    }

    private static func spread(_ rows: [TrackRow]) -> [TrackRow] {
        var rows = rows
        var index = 1
        while index < rows.count {
            let previous = artist(of: rows[index - 1])
            if artist(of: rows[index]) == previous {
                if let swap = rows[(index + 1)...].firstIndex(where: { artist(of: $0) != previous }) {
                    rows.swapAt(index, swap)
                } else {
                    let moved = rows.remove(at: index)
                    let name = artist(of: moved)
                    let slot = rows.indices.first { position in
                        artist(of: rows[position]) != name && (position == 0 || artist(of: rows[position - 1]) != name)
                    }
                    rows.insert(moved, at: slot ?? rows.count)
                    if slot == nil { break }
                }
            }
            index += 1
        }
        return rows
    }

    private static func genres(of track: TrackRow) -> [String] {
        let list = track.genreList
        return list.isEmpty && !track.genre.isEmpty ? [track.genre] : list
    }

    fileprivate static func artist(of track: TrackRow) -> String {
        track.artist.lowercased()
    }

    private static let genreLimit = 3
    private static let titleGenres = 2
    private static let artistCap = 2
    private static let lovedRating = 4
    private static let likedRating = 3
    private static let dislikedBelow = 3
    private static let shortest = 60
    private static let fallbackSeeds = 50
    private static let restDays: TimeInterval = 3
    private static let secondsPerDay: TimeInterval = 86_400
    private static let restPenalty = 0.15
    private static let focusBoost = 3.0
    private static let familiarBoost = 2.5
    private static let unplayedBoost = 1.5
    private static let likedBoost = 1.5
    public static let coverLimit = 12
}

private nonisolated struct DayGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(day: Int) {
        state = UInt64(bitPattern: Int64(day)) &* 0x9E37_79B9_7F4A_7C15
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}
