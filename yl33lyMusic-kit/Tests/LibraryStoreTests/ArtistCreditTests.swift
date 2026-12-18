import Foundation
import NavidromeKit
import Testing
@testable import LibraryStore

@Suite("Several artists per song")
struct ArtistCreditTests {
    private static let sinuswellen = FakeArtist(id: "a1", name: "Die Sinuswellen")
    private static let kammerchor = FakeArtist(id: "a7", name: "Kammerchor")
    private static let obertoene = FakeArtist(id: "a8", name: "Obertöne")

    private static var library: FakeLibrary {
        var library = FakeLibrary()
        library.artists = [sinuswellen, FakeArtist(id: "a2", name: "Various Artists")]
        library.albums = [
            FakeAlbum(id: "al1", name: "Zweite Schwingung", artistID: "a1", year: 2011, genres: ["Electronic"]),
            FakeAlbum(id: "al2", name: "Sampler", artistID: "a2", year: 2015, genres: ["Pop"], isCompilation: true),
        ]
        library.tracks = [
            FakeTrack(
                id: "t1", title: "Grundton", albumID: "al1", artistName: "Die Sinuswellen ft. Kammerchor",
                credits: [sinuswellen, kammerchor], track: 1
            ),
            FakeTrack(
                id: "t2", title: "Grundton (Obertöne Remix)", albumID: "al1", artistName: "Die Sinuswellen ft. Kammerchor",
                credits: [sinuswellen, kammerchor, obertoene], track: 2
            ),
            FakeTrack(id: "t3", title: "Stille", albumID: "al1", credits: [sinuswellen], track: 3),
            FakeTrack(id: "t4", title: "Oberton", albumID: "al2", artistName: "Obertöne", credits: [obertoene], track: 1),
        ]
        return library
    }

    private func synced() async throws -> (Harness, [TrackRow], [AlbumRow]) {
        let harness = try Harness(Self.library)
        try await harness.sync()
        return (harness, try await harness.library.trackRows(), try await harness.library.albumRows())
    }

    @Test("Every credited artist is stored with ID, name and sort name")
    func creditsAreMirrored() async throws {
        let (harness, tracks, _) = try await synced()
        let remix = try #require(tracks.first { $0.id == "t2" })
        #expect(remix.artist == "Die Sinuswellen ft. Kammerchor")
        #expect(remix.artistCredits.map(\.key) == ["a1", "a7", "a8"])
        #expect(remix.artistCredits.map(\.name) == ["Die Sinuswellen", "Kammerchor", "Obertöne"])
        #expect(remix.artistCredits.map(\.sortName) == ["die sinuswellen", "kammerchor", "obertone"])
        #expect(remix.searchText.contains("obertone"))
        #expect(remix.hasGuestArtists)
        #expect(try harness.track("t2")?.artistID == "a1")

        let solo = try #require(tracks.first { $0.id == "t3" })
        #expect(solo.artistCredits.map(\.key) == ["a1"])
        #expect(!solo.hasGuestArtists)
    }

    @Test("Without an artists list the track artist is the only credit")
    func singleArtistFallback() async throws {
        let harness = try Harness()
        try await harness.sync()
        let tracks = try await harness.library.trackRows()
        #expect(tracks.first { $0.id == "t6" }?.artistCredits == [ArtistCredit(key: "a2", name: "Émile Zeta", sortName: "emile zeta")])
        #expect(tracks.first { $0.id == "t10" }?.artistCredits.map(\.key) == ["name:nobody"])
    }

    @Test("Artists who only appear on tracks show up in the artist list")
    func artistList() async throws {
        let (_, tracks, albums) = try await synced()
        let browser = ColumnBrowser(albums: albums, tracks: tracks)
        #expect(browser.artists(genre: nil).map(\.name) == ["Die Sinuswellen", "Kammerchor", "Obertöne", "Various Artists"])
        #expect(browser.artists(genre: "Electronic").map(\.id) == ["a1", "a7", "a8"])
        #expect(browser.artists(genre: "Pop").map(\.id) == ["a8", "a2"])
        #expect(browser.albums(genre: nil, artistKey: "a8").map(\.id) == ["al2", "al1"])
        #expect(browser.albums(genre: nil, artistKey: "a7").map(\.id) == ["al1"])
    }

    @Test("Hiding guest-only artists retains compilation leads and preserves guest credits")
    func featuredOnlyArtists() async throws {
        let (_, tracks, albums) = try await synced()
        let browser = ColumnBrowser(albums: albums, tracks: tracks)
        #expect(browser.artists(includingFeaturedOnly: false).map(\.id) == ["a1", "a8", "a2"])
        #expect(browser.artists(includingFeaturedOnly: true) == browser.artists(genre: nil))
        #expect(browser.albums(genre: nil, artistKey: "a7").map(\.id) == ["al1"])
    }

    @Test("An artist's album count includes the albums they appear on")
    func albumCount() async throws {
        let (_, tracks, albums) = try await synced()
        let browser = ColumnBrowser(albums: albums, tracks: tracks)
        #expect(browser.albumCount(artistKey: "a8") == 2)
        #expect(browser.albumCount(artistKey: "a7") == 1)
        #expect(browser.albumCount(artistKey: "unknown") == 0)
        for artist in browser.artists(genre: nil) {
            #expect(browser.albumCount(artistKey: artist.id) == browser.albums(genre: nil, artistKey: artist.id).count)
        }
    }

    @Test("Filtering by artist finds every song the artist is credited on")
    func filter() async throws {
        let (_, tracks, _) = try await synced()
        #expect(Set(TrackFilter(artistKey: "a8").apply(to: tracks).map(\.id)) == ["t2", "t4"])
        #expect(Set(TrackFilter(artistKey: "a7").apply(to: tracks).map(\.id)) == ["t1", "t2"])
        #expect(Set(TrackFilter(artistKey: "a1").apply(to: tracks).map(\.id)) == ["t1", "t2", "t3"])
    }

    @Test("A remixer's page lists the remix")
    func artistPage() async throws {
        let (_, tracks, albums) = try await synced()
        let artist = try #require(Discography.artist(key: "a8", albums: albums, tracks: tracks))
        #expect(artist.name == "Obertöne")

        let split = Discography.albums(of: artist, albums: albums, tracks: tracks)
        #expect(split.own.isEmpty)
        #expect(split.appearances.map(\.id) == ["al2", "al1"])
        #expect(Discography.guestTracks(of: artist, albums: albums, tracks: tracks).map(\.id) == ["t2", "t4"])

        let main = try #require(Discography.artist(key: "a1", albums: albums, tracks: tracks))
        #expect(Discography.guestTracks(of: main, albums: albums, tracks: tracks).isEmpty)
    }

    @Test("Links fall back to the album artist when a track has no credit")
    func linkedArtists() {
        let credited = TrackRow(
            id: "t1", title: "Song", artist: "A ft. B",
            artistCredits: [ArtistCredit(id: "a", name: "A", sortName: "a"), ArtistCredit(id: "b", name: "B", sortName: "b")],
            album: "Album", albumID: "al", albumArtist: "A", albumArtistID: "a"
        )
        #expect(credited.linkedArtists.map(\.key) == ["a", "b"])
        #expect(credited.creditedArtistNames == "A & B")
        #expect(credited.involves(artistKey: "b"))

        let unknown = TrackRow(id: "t2", title: "Song", artist: "", album: "Album", albumID: "al", albumArtist: "A", albumArtistID: "a")
        #expect(unknown.artistCredits.isEmpty)
        #expect(unknown.linkedArtists.map(\.key) == ["a"])
    }

    @Test("A duo's album links each member in the order of the album artist")
    func albumArtists() async throws {
        var library = Self.library
        library.artists.append(FakeArtist(id: "a9", name: "Kammerchor & Die Sinuswellen"))
        library.albums.append(FakeAlbum(id: "al3", name: "Zwiegespräch", artistID: "a9"))
        library.tracks.append(
            FakeTrack(id: "t5", title: "Antwort", albumID: "al3", credits: [Self.sinuswellen, Self.kammerchor], track: 1)
        )
        let harness = try Harness(library)
        try await harness.sync()
        let tracks = try await harness.library.trackRows()
        let albums = try await harness.library.albumRows()

        let duo = try #require(albums.first { $0.id == "al3" })
        let duoArtists = duo.linkedArtists(in: tracks.filter { $0.albumID == "al3" })
        #expect(duoArtists.map(\.key) == ["a7", "a1"])
        #expect(duoArtists.joinedNames == "Kammerchor & Die Sinuswellen")

        let solo = try #require(albums.first { $0.id == "al1" })
        #expect(solo.linkedArtists(in: tracks.filter { $0.albumID == "al1" }).map(\.key) == ["a1"])
    }

    @Test("Credits survive the round trip through the mirror's text field")
    func creditList() {
        let credits = [
            ArtistCredit(id: "a1", name: "Die Sinuswellen", sortName: "sinuswellen"),
            ArtistCredit(id: nil, name: "Nobody", sortName: "nobody"),
        ]
        #expect(CreditList.split(CreditList.join(credits)) == credits)
        #expect(CreditList.split("").isEmpty)
    }
}
