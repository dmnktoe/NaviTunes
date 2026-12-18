import Foundation
import NavidromeKit
import Testing
@testable import LibraryStore

@Suite("Track list")
struct BrowseTests {
    private func synced() async throws -> (Harness, [TrackRow], [AlbumRow]) {
        let harness = try Harness()
        try await harness.sync()
        return (harness, try await harness.library.trackRows(), try await harness.library.albumRows())
    }

    private func ids(_ rows: [TrackRow]) -> [String] { rows.map(\.id) }

    // MARK: - Rows

    @Test("Rows contain all tracks and albums with their details")
    func rows() async throws {
        let (_, tracks, albums) = try await synced()
        #expect(Set(tracks.map(\.id)) == Set((1...10).map { "t\($0)" }))
        #expect(Set(albums.map(\.id)) == ["al1", "al2", "al3", "al4"])

        let three = try #require(tracks.first { $0.id == "t3" })
        #expect(three.title == "Three")
        #expect(three.album == "First")
        #expect(three.albumArtist == "The Alphas")
        #expect(three.rating == 5)
        #expect(three.duration == 120)
        #expect(three.trackNumber == 3)
        #expect(three.albumArtistKey == "a1")

        let guest = try #require(tracks.first { $0.id == "t9" })
        #expect(guest.artist == "The Alphas")
        #expect(guest.albumArtist == "Various Artists")
        #expect(guest.isCompilation)
        #expect(guest.suffix == "mp3")

        let second = try #require(albums.first { $0.id == "al2" })
        #expect(second.genres == ["Rock", "Indie"])
        #expect(second.artistKey == "a1")
        #expect(second.songCount == 2)
    }

    @Test("Reading rows in batches: complete and without duplicates, at any batch size",
          arguments: [1, 7, 10, 100, 273, 5_000])
    func rowsInBatches(batchSize: Int) async throws {
        let harness = try Harness(.generated(artists: 13, albumsPerArtist: 3, tracksPerAlbum: 7))
        try await harness.sync()
        for partitions in [1, 2, 6, 50] {
            let reader = LibraryReader(container: harness.library.container, batchSize: batchSize, maxPartitions: partitions)
            let tracks = try await reader.trackRows()
            #expect(tracks.count == 273, "\(partitions) ranges")
            #expect(Set(tracks.map(\.id)).count == 273, "\(partitions) ranges")
            let albums = try await reader.albumRows()
            #expect(albums.count == 39, "\(partitions) ranges")
            #expect(Set(albums.map(\.id)).count == 39, "\(partitions) ranges")
        }
    }

    // MARK: - Sorting

    @Test("By album artist: artist, album, track number")
    func sortByAlbumArtist() async throws {
        let (_, tracks, _) = try await synced()
        let sorted = tracks.sorted(using: TrackSort(.albumArtist))
        #expect(ids(sorted) == ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8", "t9", "t10"])
    }

    @Test("Descending reverses the column, albums stay in track order")
    func sortDescendingKeepsAlbumOrder() async throws {
        let (_, tracks, _) = try await synced()
        let sorted = tracks.sorted(using: TrackSort(.albumArtist, order: .reverse))
        #expect(ids(sorted) == ["t9", "t10", "t6", "t7", "t8", "t1", "t2", "t3", "t4", "t5"])
    }

    @Test("By title: ignoring accents and case")
    func sortByTitle() async throws {
        let (_, tracks, _) = try await synced()
        let sorted = tracks.sorted(using: TrackSort(.title))
        #expect(sorted.map(\.title) == ["Été", "Five", "Four", "Guest Spot", "Hiver", "One", "Printemps", "Solo", "Three", "Two"])
    }

    @Test("By duration and by rating")
    func sortByNumbers() async throws {
        let (_, tracks, _) = try await synced()
        #expect(ids(tracks.sorted(using: TrackSort(.duration, order: .reverse))) == (1...10).reversed().map { "t\($0)" })

        let byRating = tracks.sorted(using: TrackSort(.rating, order: .reverse))
        #expect(ids(byRating) == ["t3", "t1", "t2", "t9", "t4", "t5", "t6", "t7", "t8", "t10"])
    }

    @Test("Every column yields an unambiguous order, however the rows arrive")
    func sortIsStable() async throws {
        let (_, tracks, _) = try await synced()
        for field in TrackSortField.allCases {
            for order in [SortOrder.forward, .reverse] {
                let sort = TrackSort(field, order: order)
                let a = tracks.sorted(using: sort)
                let b = tracks.reversed().sorted(using: sort)
                #expect(ids(a) == ids(b), "Column \(field), \(order)")
            }
        }
    }

    // MARK: - Filter

    @Test("Search: all words must occur, accents and case do not matter")
    func search() async throws {
        let (_, tracks, albums) = try await synced()
        let sort = TrackSort(.albumArtist)
        func found(_ text: String) -> [String] { ids(TrackFilter(search: text).apply(to: tracks).sorted(using: sort)) }

        #expect(found("alphas") == ["t1", "t2", "t3", "t4", "t5", "t9"])
        #expect(found("ALPHAS guest") == ["t9"])
        #expect(found("guest alphas") == ["t9"])
        #expect(found("ete") == ["t6"])
        #expect(found("Été") == ["t6"])
        #expect(found("doesnotexist") == [])
        #expect(found("   ").count == 10)
        #expect(TrackFilter(search: "  ").isEmpty)

        #expect(TrackFilter(search: "sampler").apply(to: albums).map(\.id) == ["al4"])
        #expect(TrackFilter(search: "ca ira emile").apply(to: albums).map(\.id) == ["al3"])
    }

    @Test("Selection in the column browser limits tracks and albums")
    func browserFilter() async throws {
        let (_, tracks, albums) = try await synced()
        let sort = TrackSort(.albumArtist)
        func found(_ filter: TrackFilter) -> [String] { ids(filter.apply(to: tracks).sorted(using: sort)) }

        #expect(found(TrackFilter(genre: "Indie")) == ["t4", "t5"])
        #expect(found(TrackFilter(genre: "Rock")) == ["t1", "t2", "t3", "t4", "t5"])
        #expect(found(TrackFilter(artistKey: "a1")) == ["t1", "t2", "t3", "t4", "t5"])
        #expect(found(TrackFilter(artistKey: "a3")) == ["t9", "t10"])
        #expect(found(TrackFilter(albumID: "al3")) == ["t6", "t7", "t8"])
        #expect(found(TrackFilter(search: "two", genre: "Rock")) == ["t2"])
        #expect(found(TrackFilter(genre: "Pop", artistKey: "a1")) == [])

        #expect(Set(TrackFilter(genre: "Rock").apply(to: albums).map(\.id)) == ["al1", "al2"])
        #expect(TrackFilter(artistKey: "a2").apply(to: albums).map(\.id) == ["al3"])
    }

    @Test("The compilations filter keeps only compilation albums and their tracks")
    func compilationsFilter() async throws {
        let (_, tracks, albums) = try await synced()
        let compilations = TrackFilter(compilationsOnly: true)
        #expect(!compilations.isEmpty)
        #expect(compilations.apply(to: albums).map(\.id) == ["al4"])
        #expect(Set(compilations.apply(to: tracks).map(\.id)) == ["t9", "t10"])
        #expect(TrackFilter(genre: "Rock", compilationsOnly: true).apply(to: albums).isEmpty)
    }

    @Test("Column browser: genres, artists and albums depend on each other")
    func columnBrowser() async throws {
        let (_, _, albums) = try await synced()
        let browser = ColumnBrowser(albums: albums)

        #expect(browser.genres == ["Chanson", "Indie", "Pop", "Rock"])
        #expect(browser.artists(genre: nil).map(\.name) == ["The Alphas", "Émile Zeta", "Various Artists"])
        #expect(browser.artists(genre: "Indie").map(\.name) == ["The Alphas"])
        #expect(browser.artists(genre: "Pop").map(\.id) == ["a3"])
        #expect(browser.albums(genre: nil, artistKey: nil).map(\.name) == ["Ça ira", "First", "Sampler", "Second"])
        #expect(browser.albums(genre: nil, artistKey: "a1").map(\.name) == ["First", "Second"])
        #expect(browser.albums(genre: "Indie", artistKey: nil).map(\.name) == ["Second"])
        #expect(browser.albums(genre: "Chanson", artistKey: "a1").isEmpty)
    }

    @Test("Artist covers come from the artist records; artists known only by name have none")
    func artistCovers() async throws {
        let (harness, _, albums) = try await synced()
        let covers = try await harness.library.artistCovers()
        let browser = ColumnBrowser(albums: albums)

        #expect(browser.artists(genre: "Pop").map { covers.coverArt(artistKey: $0.id) } == ["ar-a3"])
        #expect(covers.coverArt(artistKey: ArtistKey.make(id: nil, sortName: "alphas")) == nil)
        #expect(covers.coverArt(artistKey: "") == nil)

        let listed = ArtistCovers(["a1": "ar-a1_5f2c", "a2": nil])
        #expect(listed.coverArt(artistKey: "a1") == "ar-a1_5f2c")
        #expect(listed.coverArt(artistKey: "a2") == nil)
        #expect(listed.coverArt(artistKey: "a9") == "ar-a9")
    }

    // MARK: - Ratings and favorites

    @Test("A play is counted in the mirror and its time is remembered")
    func recordPlay() async throws {
        let (harness, _, _) = try await synced()
        let before = try #require(try harness.track("t1")).playCount
        let first = Date(timeIntervalSince1970: 1_800_000_000)

        try await harness.library.recordPlay(trackID: "t1", at: first)
        try await harness.library.recordPlay(trackID: "t1", at: first.addingTimeInterval(-600))
        #expect(try harness.track("t1")?.playCount == before + 2)
        #expect(try harness.track("t1")?.lastPlayed == first)
        let rows = try await harness.library.trackRows()
        #expect(rows.first { $0.id == "t1" }?.playCount == before + 2)
        #expect(rows.first { $0.id == "t1" }?.lastPlayed == first)

        try await harness.library.recordPlay(trackID: "does-not-exist", at: first)
    }

    @Test("ReplayGain values reach the rows")
    func replayGainInRows() async throws {
        let harness = try Harness()
        harness.server.update { library in
            guard let index = library.tracks.firstIndex(where: { $0.id == "t2" }) else { return }
            library.tracks[index].replayGain = ["trackGain": -6.5, "albumGain": -5, "trackPeak": 0.988, "albumPeak": 0.99]
        }
        try await harness.sync()
        let rows = try await harness.library.trackRows()
        let tagged = rows.filter { $0.trackGain != nil }
        #expect(tagged.map(\.id) == ["t2"])
        #expect(tagged.first?.trackGain == -6.5)
        #expect(tagged.first?.albumGain == -5)
        #expect(tagged.first?.trackPeak == 0.988)
        #expect(tagged.first?.albumPeak == 0.99)
        #expect(rows.count > 1)
    }

    @Test("A rating goes to the server and is in the mirror afterwards")
    func rating() async throws {
        let (harness, _, _) = try await synced()
        harness.server.resetLog()

        try await harness.library.setRating(4, trackIDs: ["t1", "t2"], using: harness.client)
        #expect(harness.server.count(of: "setRating") == 2)
        #expect(try harness.track("t1")?.rating == 4)
        #expect(try harness.track("t2")?.rating == 4)
        #expect(try harness.track("t4")?.rating == 0)
        let rows = try await harness.library.trackRows()
        #expect(rows.first { $0.id == "t2" }?.rating == 4)

        let summary = try await harness.sync(.full)
        #expect(summary.tracks.updated == 0)

        try await harness.library.setRating(0, trackIDs: ["t1"], using: harness.client)
        #expect(try harness.track("t1")?.rating == 0)
        try await harness.library.setRating(9, trackIDs: ["t4"], using: harness.client)
        #expect(try harness.track("t4")?.rating == 5)
    }

    @Test("If the server refuses midway, only what it accepted applies locally")
    func ratingFailure() async throws {
        let (harness, _, _) = try await synced()
        harness.server.resetLog()
        harness.server.fail("setRating", onCall: 2)

        await #expect(throws: (any Error).self) {
            try await harness.library.setRating(3, trackIDs: ["t1", "t2", "t4"], using: harness.client)
        }
        #expect(try harness.track("t1")?.rating == 3)
        #expect(try harness.track("t2")?.rating == 0)
        #expect(try harness.track("t4")?.rating == 0)
    }

    @Test("Setting and removing favorites")
    func favorites() async throws {
        let (harness, _, _) = try await synced()
        harness.server.resetLog()

        try await harness.library.setStarred(true, trackIDs: ["t6", "t7"], using: harness.client)
        #expect(harness.server.count(of: "star") == 1)
        #expect(try harness.track("t6")?.isStarred == true)
        #expect(try harness.track("t7")?.isStarred == true)
        let rows = try await harness.library.trackRows()
        #expect(rows.filter(\.isStarred).map(\.id).sorted() == ["t6", "t7"])

        try await harness.library.setStarred(false, trackIDs: ["t6"], using: harness.client)
        #expect(harness.server.count(of: "unstar") == 1)
        #expect(try harness.track("t6")?.isStarred == false)
        #expect(try harness.track("t7")?.isStarred == true)

        harness.server.fail("star", onCall: 2)
        await #expect(throws: (any Error).self) {
            try await harness.library.setStarred(true, trackIDs: ["t1"], using: harness.client)
        }
        #expect(try harness.track("t1")?.isStarred == false)
    }
}

