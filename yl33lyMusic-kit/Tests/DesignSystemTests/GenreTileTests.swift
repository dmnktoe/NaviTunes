import DesignSystem
import Testing

struct GenreTileTests {
    @Test func genresGetDistinctCoversWhenTheyCan() {
        let candidates = ["Pop": ["gta", "a"], "Hip-Hop": ["gta", "b"], "R&B": ["gta", "c"]]
        let covers = GenreTile.assignCovers(genres: ["Pop", "Hip-Hop", "R&B"], candidates: candidates, seed: 7)
        #expect(Set(covers.values).count == 3)
    }

    @Test func aGenreWithOnlySharedCoversStillGetsOne() {
        let candidates = ["Pop": ["gta"], "R&B": ["gta"]]
        let covers = GenreTile.assignCovers(genres: ["Pop", "R&B"], candidates: candidates, seed: 1)
        #expect(covers == ["Pop": "gta", "R&B": "gta"])
    }

    @Test func theSameSeedPicksTheSameCovers() {
        let candidates = ["Pop": ["a", "b", "c", "d"], "Rock": ["e", "f", "g"]]
        let first = GenreTile.assignCovers(genres: ["Pop", "Rock"], candidates: candidates, seed: 42)
        let second = GenreTile.assignCovers(genres: ["Pop", "Rock"], candidates: candidates, seed: 42)
        #expect(first == second)
    }

    @Test func differentDaysCanPickDifferentCovers() {
        let candidates = ["Pop": (0..<20).map { "cover\($0)" }]
        let picks = Set((0..<10).compactMap { GenreTile.assignCovers(genres: ["Pop"], candidates: candidates, seed: $0)["Pop"] })
        #expect(picks.count > 1)
    }
}
