import Foundation
import Testing
@testable import LibraryStore

@Suite("Track mix")
struct TrackMixTests {
    /// Repeatable random numbers (SplitMix64), so a shuffled mix is the same in every run.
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

    private func track(_ id: String, genre: String = "Rock", year: Int = 1990) -> TrackRow {
        TrackRow(
            id: id, title: id, artist: "Artist", album: "Album", albumID: "al", albumArtist: "Artist",
            albumArtistID: "a", genre: genre, year: year
        )
    }

    // MARK: - Server suggestions

    @Test("Suggestions: chosen track first, unknown and repeated ones left out")
    func suggestions() {
        let ids = TrackMix.fromSuggestions(
            seedID: "s", suggestionIDs: ["a", "x", "b", "a", "s", "c"], knownIDs: ["s", "a", "b", "c"]
        )
        #expect(ids == ["s", "a", "b", "c"])
    }

    @Test("Suggestions: nothing usable gives an empty mix")
    func noSuggestions() {
        #expect(TrackMix.fromSuggestions(seedID: "s", suggestionIDs: [], knownIDs: ["s"]).isEmpty)
        #expect(TrackMix.fromSuggestions(seedID: "s", suggestionIDs: ["x", "s"], knownIDs: ["s"]).isEmpty)
    }

    @Test("Suggestions: at most the limit")
    func suggestionLimit() {
        let many = (0..<80).map { "t\($0)" }
        let ids = TrackMix.fromSuggestions(seedID: "s", suggestionIDs: many, knownIDs: Set(many))
        #expect(ids.count == TrackMix.limit)
        #expect(ids.first == "s")
    }

    // MARK: - Local mix

    @Test("Local: same genre and nearby year, chosen track first")
    func local() {
        let seed = track("s", genre: "Rock", year: 1990)
        let library = [
            seed,
            track("near", genre: "Rock", year: 1994),
            track("edge", genre: "Rock", year: 1985),
            track("far", genre: "Rock", year: 2001),
            track("noYear", genre: "Rock", year: 0),
            track("jazz", genre: "Jazz", year: 1990),
        ]
        var generator = SeededGenerator(state: 1)
        let ids = TrackMix.local(seed: seed, in: library, using: &generator)
        #expect(ids.first == "s")
        #expect(Set(ids) == ["s", "near", "edge"])
        #expect(ids.count == 3, "No duplicates")
    }

    @Test("Local: without a year the genre alone decides")
    func localWithoutYear() {
        let seed = track("s", genre: "Rock", year: 0)
        let library = [seed, track("old", year: 1960), track("new", year: 2020), track("jazz", genre: "Jazz")]
        var generator = SeededGenerator(state: 2)
        #expect(Set(TrackMix.local(seed: seed, in: library, using: &generator)) == ["s", "old", "new"])
    }

    @Test("Local: no genre or no match gives an empty mix")
    func localEmpty() {
        var generator = SeededGenerator(state: 3)
        let untagged = track("s", genre: "")
        #expect(TrackMix.local(seed: untagged, in: [untagged, track("a", genre: "")], using: &generator).isEmpty)

        let lonely = track("s", genre: "Polka")
        #expect(TrackMix.local(seed: lonely, in: [lonely, track("a")], using: &generator).isEmpty)
    }

    @Test("Local: at most the limit, shuffled, the same with the same random numbers")
    func localLimitAndShuffle() {
        let seed = track("s")
        let library = [seed] + (0..<120).map { track("t\($0)") }
        var first = SeededGenerator(state: 42)
        var second = SeededGenerator(state: 42)
        let a = TrackMix.local(seed: seed, in: library, using: &first)
        let b = TrackMix.local(seed: seed, in: library, using: &second)
        #expect(a.count == TrackMix.limit)
        #expect(a == b)
        #expect(a.first == "s")
        #expect(Array(a.dropFirst()) != (0..<(TrackMix.limit - 1)).map { "t\($0)" }, "Shuffled, not in library order")
    }
}
