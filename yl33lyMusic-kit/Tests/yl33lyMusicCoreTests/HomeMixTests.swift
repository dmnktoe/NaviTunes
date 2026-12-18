import Foundation
import LibraryStore
import Testing
@testable import yl33lyMusicCore

@Suite("Home mixes")
struct HomeMixTests {
    private struct SeededGenerator: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private func track(
        _ id: String, artist: String = "Artist", album: String = "Album", genre: String = "Rock", year: Int = 1990,
        trackNumber: Int = 0, duration: Int = 0, rating: Int = 0, isStarred: Bool = false, playCount: Int = 0,
        lastPlayed: Date? = nil, cover: String? = nil
    ) -> TrackRow {
        TrackRow(
            id: id, title: id, artist: artist, album: album, albumID: album, albumArtist: artist, albumArtistID: artist,
            genre: genre, year: year, trackNumber: trackNumber, duration: duration, rating: rating, isStarred: isStarred,
            playCount: playCount, lastPlayed: lastPlayed, coverArt: cover
        )
    }

    // MARK: - Decades

    @Test("Decades: only the five shown decades, in order, empty ones left out")
    func decadeBuckets() {
        let decades = Decade.group([
            track("a", year: 1975), track("b", year: 1984), track("c", year: 2003),
            track("d", year: 2029), track("e", year: 0), track("f", year: 1989),
        ], minimumSongs: 1)
        #expect(decades.map(\.startYear) == [1980, 2000, 2020])
        #expect(decades.first?.trackIDs.sorted() == ["b", "f"])
    }

    @Test("Decades: songs play by year, then album and track number")
    func decadeOrder() {
        let decades = Decade.group([
            track("late", album: "A", year: 1999),
            track("second", album: "B", year: 1991, trackNumber: 2),
            track("first", album: "B", year: 1991, trackNumber: 1),
            track("early", album: "Z", year: 1990),
        ], minimumSongs: 1)
        #expect(decades.first?.trackIDs == ["early", "first", "second", "late"])
    }

    @Test("Decades: the most played covers lead the mosaic")
    func decadeCovers() {
        let decades = Decade.group([
            track("a", year: 2011, playCount: 1, cover: "quiet"),
            track("b", year: 2012, playCount: 9, cover: "loud"),
            track("c", year: 2013, playCount: 4, cover: "middle"),
            track("d", year: 2014, cover: "never"),
            track("e", year: 2015, cover: "silent"),
            track("f", year: 2016, playCount: 2, cover: "loud"),
        ], minimumSongs: 1)
        #expect(decades.first?.coverIDs == ["loud", "middle", "quiet", "never"])
    }

    @Test("Decades: a decade needs ten songs to show")
    func decadeMinimum() {
        let eighties = (0..<9).map { track("e\($0)", year: 1985) }
        let nineties = (0..<10).map { track("n\($0)", year: 1995) }
        #expect(Decade.group(eighties + nineties).map(\.startYear) == [1990])
    }

    // MARK: - Daily mix

    private func library() -> [TrackRow] {
        var rows: [TrackRow] = []
        for index in 0..<30 {
            rows.append(track("fav\(index)", artist: "Fav \(index % 10)", genre: "Indie", isStarred: true, cover: "c\(index)"))
        }
        for index in 0..<60 {
            rows.append(track("indie\(index)", artist: "Indie \(index % 20)", genre: "Indie"))
        }
        for index in 0..<60 {
            rows.append(track("jazz\(index)", artist: "Jazz \(index % 20)", genre: "Jazz"))
        }
        return rows
    }

    @Test("Daily mix: 25 songs from favorites and their genres")
    func dailyMixMakeup() {
        var generator = SeededGenerator(state: 1)
        let mix = DailyMix.make(from: library(), using: &generator)
        #expect(mix.trackIDs.count == DailyMix.size)
        #expect(Set(mix.trackIDs).count == DailyMix.size)
        #expect(mix.favoriteCount == DailyMix.favoriteShare)
        #expect(!mix.trackIDs.contains { $0.hasPrefix("jazz") })
        #expect(mix.genres == ["Indie"])
        #expect(mix.coverIDs.count == DailyMix.favoriteShare)
        #expect(Set(mix.coverIDs).count == mix.coverIDs.count)
    }

    @Test("Daily mix: the same day gives the same mix, another day a different one")
    func dailyMixIsStable() async {
        let rows = library()
        let day = Date(timeIntervalSinceReferenceDate: 820_000_000)
        let first = await DailyMix.make(from: rows, on: day)
        let again = await DailyMix.make(from: Array(rows.reversed()), on: day)
        let tomorrow = await DailyMix.make(from: rows, on: day.addingTimeInterval(86_400))
        #expect(first == again)
        #expect(first.trackIDs != tomorrow.trackIDs)
    }

    @Test("Daily mix: no artist more than twice while others are left")
    func dailyMixSpreadsArtists() {
        var generator = SeededGenerator(state: 7)
        let mix = DailyMix.make(from: library(), using: &generator)
        let rows = Dictionary(uniqueKeysWithValues: library().map { ($0.id, $0) })
        let artists = mix.trackIDs.compactMap { rows[$0]?.artist }
        #expect(Dictionary(grouping: artists, by: { $0 }).values.allSatisfy { $0.count <= 2 })
        #expect(zip(artists, artists.dropFirst()).allSatisfy { $0 != $1 })
    }

    @Test("Daily mix: without favorites the most played songs lead")
    func dailyMixFallsBackToPlays() {
        var generator = SeededGenerator(state: 3)
        let rows = [
            track("played", artist: "A", genre: "Soul", playCount: 12),
            track("soul", artist: "B", genre: "Soul"),
            track("metal", artist: "C", genre: "Metal"),
        ]
        let mix = DailyMix.make(from: rows, using: &generator)
        #expect(Set(mix.trackIDs) == ["played", "soul"])
    }

    @Test("Daily mix: disliked songs and short interludes stay out")
    func dailyMixSkipsDislikesAndInterludes() {
        let rows = library() + [
            track("disliked", artist: "Disliked", genre: "Indie", rating: 1),
            track("meh", artist: "Meh", genre: "Indie", rating: 2),
            track("intro", artist: "Intro", genre: "Indie", duration: 25),
        ]
        for state in UInt64(1)...20 {
            var generator = SeededGenerator(state: state)
            let mix = DailyMix.make(from: rows, using: &generator)
            #expect(mix.trackIDs.allSatisfy { !["disliked", "meh", "intro"].contains($0) })
        }
    }

    @Test("Daily mix: favorites heard in the last days mostly rest")
    func dailyMixRestsRecentFavorites() {
        let now = Date(timeIntervalSinceReferenceDate: 820_000_000)
        var rows = (0..<10).map { track("fresh\($0)", artist: "Fresh \($0)", genre: "Indie", isStarred: true) }
        rows += (0..<20).map {
            track("rested\($0)", artist: "Rested \($0)", genre: "Indie", isStarred: true, lastPlayed: now.addingTimeInterval(-86_400))
        }
        rows += (0..<60).map { track("indie\($0)", artist: "Indie \($0 % 20)", genre: "Indie") }
        var fresh = 0
        for state in UInt64(1)...20 {
            var generator = SeededGenerator(state: state)
            let mix = DailyMix.make(from: rows, on: now, using: &generator)
            fresh += mix.trackIDs.count(where: { $0.hasPrefix("fresh") })
        }
        #expect(fresh >= 110)
    }

    @Test("Daily mix: the genre focus moves between days")
    func dailyMixRotatesGenres() async {
        var rows: [TrackRow] = []
        for genre in ["Indie", "Jazz", "Soul", "Metal", "Folk", "House"] {
            for index in 0..<12 {
                rows.append(track("\(genre)\(index)", artist: "\(genre) \(index % 6)", genre: genre, isStarred: index < 4))
            }
        }
        let start = Date(timeIntervalSinceReferenceDate: 820_000_000)
        var titles = Set<String>()
        for day in 0..<7 {
            titles.insert(await DailyMix.make(from: rows, on: start.addingTimeInterval(Double(day) * 86_400)).title)
        }
        #expect(titles.count > 1)
    }

    @Test("Daily mix: an unplayed library without favorites has no mix")
    func dailyMixEmpty() {
        var generator = SeededGenerator(state: 3)
        #expect(DailyMix.make(from: [track("a")], using: &generator).trackIDs.isEmpty)
    }
}
