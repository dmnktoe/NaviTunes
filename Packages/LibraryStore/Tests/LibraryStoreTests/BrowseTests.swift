import Foundation
import NavidromeKit
import Testing
@testable import LibraryStore

@Suite("Titelliste")
struct BrowseTests {
    private func synced() async throws -> (Harness, [TrackRow], [AlbumRow]) {
        let harness = try Harness()
        try await harness.sync()
        return (harness, try await harness.library.trackRows(), try await harness.library.albumRows())
    }

    private func ids(_ rows: [TrackRow]) -> [String] { rows.map(\.id) }

    // MARK: - Zeilen

    @Test("Zeilen enthalten alle Titel und Alben mit ihren Angaben")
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

    @Test("Zeilen lesen in Portionen: vollständig und ohne Doppelte, bei jeder Portionsgröße",
          arguments: [1, 7, 10, 100, 273, 5_000])
    func rowsInBatches(batchSize: Int) async throws {
        // IDs wie „t9-…“ und „t10-…“ sortieren sprachabhängig anders als byteweise.
        let harness = try Harness(.generated(artists: 13, albumsPerArtist: 3, tracksPerAlbum: 7))
        try await harness.sync()
        // Mit einem und mit mehreren gleichzeitig gelesenen Bereichen.
        for partitions in [1, 2, 6, 50] {
            let reader = LibraryReader(container: harness.library.container, batchSize: batchSize, maxPartitions: partitions)
            let tracks = try await reader.trackRows()
            #expect(tracks.count == 273, "\(partitions) Bereiche")
            #expect(Set(tracks.map(\.id)).count == 273, "\(partitions) Bereiche")
            let albums = try await reader.albumRows()
            #expect(albums.count == 39, "\(partitions) Bereiche")
            #expect(Set(albums.map(\.id)).count == 39, "\(partitions) Bereiche")
        }
    }

    // MARK: - Sortierung

    @Test("Nach Albuminterpret: Interpret, Album, Titelnummer")
    func sortByAlbumArtist() async throws {
        let (_, tracks, _) = try await synced()
        let sorted = tracks.sorted(using: TrackSort(.albumArtist))
        // „The Alphas“ steht unter A, „Émile“ unter E.
        #expect(ids(sorted) == ["t1", "t2", "t3", "t4", "t5", "t6", "t7", "t8", "t9", "t10"])
    }

    @Test("Absteigend dreht die Spalte um, Alben bleiben in Titelreihenfolge")
    func sortDescendingKeepsAlbumOrder() async throws {
        let (_, tracks, _) = try await synced()
        let sorted = tracks.sorted(using: TrackSort(.albumArtist, order: .reverse))
        #expect(ids(sorted) == ["t9", "t10", "t6", "t7", "t8", "t1", "t2", "t3", "t4", "t5"])
    }

    @Test("Nach Titel: ohne Rücksicht auf Akzente und Großschreibung")
    func sortByTitle() async throws {
        let (_, tracks, _) = try await synced()
        let sorted = tracks.sorted(using: TrackSort(.title))
        #expect(sorted.map(\.title) == ["Été", "Five", "Four", "Guest Spot", "Hiver", "One", "Printemps", "Solo", "Three", "Two"])
    }

    @Test("Nach Dauer und nach Bewertung")
    func sortByNumbers() async throws {
        let (_, tracks, _) = try await synced()
        #expect(ids(tracks.sorted(using: TrackSort(.duration, order: .reverse))) == (1...10).reversed().map { "t\($0)" })

        // Bewertung absteigend: der eine bewertete Titel zuerst, der Rest nach Interpret und Album.
        let byRating = tracks.sorted(using: TrackSort(.rating, order: .reverse))
        #expect(ids(byRating) == ["t3", "t1", "t2", "t9", "t4", "t5", "t6", "t7", "t8", "t10"])
    }

    @Test("Jede Spalte liefert eine eindeutige Reihenfolge, egal wie die Zeilen ankommen")
    func sortIsStable() async throws {
        let (_, tracks, _) = try await synced()
        for field in TrackSortField.allCases {
            for order in [SortOrder.forward, .reverse] {
                let sort = TrackSort(field, order: order)
                let a = tracks.sorted(using: sort)
                let b = tracks.reversed().sorted(using: sort)
                #expect(ids(a) == ids(b), "Spalte \(field), \(order)")
            }
        }
    }

    // MARK: - Filter

    @Test("Suche: alle Wörter müssen vorkommen, Akzente und Großschreibung egal")
    func search() async throws {
        let (_, tracks, albums) = try await synced()
        let sort = TrackSort(.albumArtist)
        func found(_ text: String) -> [String] { ids(TrackFilter(search: text).apply(to: tracks).sorted(using: sort)) }

        #expect(found("alphas") == ["t1", "t2", "t3", "t4", "t5", "t9"])
        #expect(found("ALPHAS guest") == ["t9"])
        #expect(found("guest alphas") == ["t9"])
        #expect(found("ete") == ["t6"])
        #expect(found("Été") == ["t6"])
        #expect(found("gibtsnicht") == [])
        #expect(found("   ").count == 10)
        #expect(TrackFilter(search: "  ").isEmpty)

        #expect(TrackFilter(search: "sampler").apply(to: albums).map(\.id) == ["al4"])
        #expect(TrackFilter(search: "ca ira emile").apply(to: albums).map(\.id) == ["al3"])
    }

    @Test("Auswahl im Spaltenbrowser schränkt Titel und Alben ein")
    func browserFilter() async throws {
        let (_, tracks, albums) = try await synced()
        let sort = TrackSort(.albumArtist)
        func found(_ filter: TrackFilter) -> [String] { ids(filter.apply(to: tracks).sorted(using: sort)) }

        #expect(found(TrackFilter(genre: "Indie")) == ["t4", "t5"])
        #expect(found(TrackFilter(genre: "Rock")) == ["t1", "t2", "t3", "t4", "t5"])
        #expect(found(TrackFilter(artistKey: "a1")) == ["t1", "t2", "t3", "t4", "t5"])
        // Sampler gehören zum Albuminterpreten, nicht zu den einzelnen Gästen.
        #expect(found(TrackFilter(artistKey: "a3")) == ["t9", "t10"])
        #expect(found(TrackFilter(albumID: "al3")) == ["t6", "t7", "t8"])
        #expect(found(TrackFilter(search: "two", genre: "Rock")) == ["t2"])
        #expect(found(TrackFilter(genre: "Pop", artistKey: "a1")) == [])

        #expect(Set(TrackFilter(genre: "Rock").apply(to: albums).map(\.id)) == ["al1", "al2"])
        #expect(TrackFilter(artistKey: "a2").apply(to: albums).map(\.id) == ["al3"])
    }

    @Test("Spaltenbrowser: Genres, Interpreten und Alben hängen voneinander ab")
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

    // MARK: - Bewertung und Favoriten

    @Test("Eine Wiedergabe zählt im Spiegel mit und merkt sich den Zeitpunkt")
    func recordPlay() async throws {
        let (harness, _, _) = try await synced()
        let before = try #require(try harness.track("t1")).playCount
        let first = Date(timeIntervalSince1970: 1_800_000_000)

        try await harness.library.recordPlay(trackID: "t1", at: first)
        try await harness.library.recordPlay(trackID: "t1", at: first.addingTimeInterval(-600))
        #expect(try harness.track("t1")?.playCount == before + 2)
        // Ein älterer Zeitpunkt überschreibt den neueren nicht.
        #expect(try harness.track("t1")?.lastPlayed == first)
        let rows = try await harness.library.trackRows()
        #expect(rows.first { $0.id == "t1" }?.playCount == before + 2)
        #expect(rows.first { $0.id == "t1" }?.lastPlayed == first)

        // Unbekannte Titel sind kein Fehler.
        try await harness.library.recordPlay(trackID: "gibt-es-nicht", at: first)
    }

    @Test("ReplayGain-Angaben kommen bis in die Zeilen")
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

    @Test("Bewertung geht an den Server und steht danach im Spiegel")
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

        // Server und Spiegel sind sich einig: Ein vollständiger Abgleich ändert nichts.
        let summary = try await harness.sync(.full)
        #expect(summary.tracks.updated == 0)

        try await harness.library.setRating(0, trackIDs: ["t1"], using: harness.client)
        #expect(try harness.track("t1")?.rating == 0)
        try await harness.library.setRating(9, trackIDs: ["t4"], using: harness.client)
        #expect(try harness.track("t4")?.rating == 5)
    }

    @Test("Lehnt der Server mittendrin ab, gilt lokal nur, was er angenommen hat")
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

    @Test("Favoriten setzen und entfernen")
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
