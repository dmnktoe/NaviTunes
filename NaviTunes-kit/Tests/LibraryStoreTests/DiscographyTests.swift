import Foundation
import Testing
@testable import LibraryStore

@Suite("Album and artist pages")
struct DiscographyTests {
    private func track(
        _ id: String, artist: String = "Alpha", album: String = "First", albumID: String? = "al1",
        albumArtist: String = "Alpha", albumArtistID: String? = "a1", disc: Int = 1, number: Int = 0,
        plays: Int = 0, lastPlayed: Date? = nil
    ) -> TrackRow {
        TrackRow(
            id: id, title: "Song \(id)", artist: artist, album: album, albumID: albumID,
            albumArtist: albumArtist, albumArtistID: albumArtistID, trackNumber: number, discNumber: disc,
            playCount: plays, lastPlayed: lastPlayed
        )
    }

    private func album(_ id: String, artist: String = "Alpha", artistID: String? = "a1", year: Int, compilation: Bool = false) -> AlbumRow {
        var row = AlbumRow(id: id, name: "Album \(id)", artist: artist, artistID: artistID, year: year)
        row.isCompilation = compilation
        return row
    }

    private var alpha: ArtistIdentity { ArtistIdentity(key: "a1", name: "Alpha", sortName: SortKey.make("Alpha")) }

    @Test("An album's tracks are grouped by disc, each disc in track order")
    func discs() {
        let tracks = [
            track("t4", disc: 2, number: 1),
            track("t2", disc: 1, number: 2),
            track("t9", albumID: "al2", number: 1),
            track("t1", disc: 1, number: 1),
            track("t5", disc: 2, number: 2),
        ]
        let discs = Discography.discs(albumID: "al1", in: tracks)
        #expect(discs.map(\.number) == [1, 2])
        #expect(discs[0].tracks.map(\.id) == ["t1", "t2"])
        #expect(discs[1].tracks.map(\.id) == ["t4", "t5"])
    }

    @Test("A missing disc number counts as disc 1")
    func missingDiscNumber() {
        let tracks = [track("t2", disc: 1, number: 2), track("t1", disc: 0, number: 1)]
        let discs = Discography.discs(albumID: "al1", in: tracks)
        #expect(discs.count == 1)
        #expect(discs[0].number == 1)
        #expect(discs[0].tracks.map(\.id) == ["t1", "t2"])
    }

    @Test("Albums newest first, within a year by name")
    func newestFirst() {
        let albums = [album("b", year: 2001), album("c", year: 2010), album("a", year: 2001), album("d", year: 0)]
        #expect(Discography.newestFirst(albums).map(\.id) == ["c", "a", "b", "d"])
    }

    @Test("More by the artist: the other albums of the same album artist")
    func moreAlbums() {
        let albums = [
            album("al1", year: 2000), album("al2", year: 2005), album("al3", artist: "Beta", artistID: "b1", year: 2020),
            album("al4", year: 1990),
        ]
        let more = Discography.moreAlbums(like: albums[0], in: albums)
        #expect(more.map(\.id) == ["al2", "al4"])
    }

    @Test("The artist is named after their albums, or after their tracks")
    func artistIdentity() {
        let albums = [album("al1", year: 2000)]
        let tracks = [track("t1", albumID: nil, albumArtist: "Gamma", albumArtistID: "g1")]
        #expect(Discography.artist(key: "a1", albums: albums, tracks: tracks)?.name == "Alpha")
        #expect(Discography.artist(key: "g1", albums: albums, tracks: tracks)?.name == "Gamma")
        #expect(Discography.artist(key: "nobody", albums: albums, tracks: tracks) == nil)
    }

    @Test("Own albums and appearances are separate: compilations and guest tracks count as appearances")
    func ownAlbumsAndAppearances() {
        let albums = [
            album("own-old", year: 1999),
            album("own-new", year: 2015),
            album("best-of", year: 2010, compilation: true),
            album("guest", artist: "Beta", artistID: "b1", year: 2012),
            album("unrelated", artist: "Beta", artistID: "b1", year: 2020),
        ]
        let tracks = [
            track("t1", albumID: "own-old"),
            track("t2", albumID: "own-new"),
            track("t3", albumID: "best-of"),
            track("t4", artist: "Alpha", albumID: "guest", albumArtist: "Beta", albumArtistID: "b1"),
            track("t5", artist: "Beta", albumID: "guest", albumArtist: "Beta", albumArtistID: "b1"),
            track("t6", artist: "Beta", albumID: "unrelated", albumArtist: "Beta", albumArtistID: "b1"),
        ]
        let split = Discography.albums(of: alpha, albums: albums, tracks: tracks)
        #expect(split.own.map(\.id) == ["own-new", "own-old"])
        #expect(split.appearances.map(\.id) == ["guest", "best-of"])
    }

    @Test("Everything by the artist: album by album, and only the artist's tracks from other artists' albums")
    func tracksOfArtist() {
        let albums = [album("new", year: 2015), album("old", year: 1999), album("guest", artist: "Beta", artistID: "b1", year: 2012)]
        let tracks = [
            track("old-2", albumID: "old", number: 2),
            track("new-1", albumID: "new", number: 1),
            track("old-1", albumID: "old", number: 1),
            track("guest-alpha", artist: "Alpha", albumID: "guest", albumArtist: "Beta", albumArtistID: "b1", number: 3),
            track("guest-beta", artist: "Beta", albumID: "guest", albumArtist: "Beta", albumArtistID: "b1", number: 1),
            track("loose", albumID: nil, number: 1),
        ]
        let ordered = Discography.tracks(of: alpha, albums: albums, tracks: tracks)
        #expect(ordered.map(\.id) == ["new-1", "old-1", "old-2", "guest-alpha", "loose"])
    }

    @Test("Top tracks: most plays first, then most recently played; unplayed tracks are left out")
    func topTracks() {
        let earlier = Date(timeIntervalSince1970: 1_000)
        let later = Date(timeIntervalSince1970: 2_000)
        let tracks = [
            track("rare", plays: 1),
            track("never", plays: 0),
            track("often", plays: 9),
            track("tie-old", plays: 4, lastPlayed: earlier),
            track("tie-new", plays: 4, lastPlayed: later),
            track("other", artist: "Beta", albumID: "x", albumArtist: "Beta", albumArtistID: "b1", plays: 50),
            track("guest", artist: "Alpha", albumID: "x", albumArtist: "Beta", albumArtistID: "b1", plays: 2),
        ]
        let top = Discography.topTracks(of: alpha, in: tracks, limit: 10)
        #expect(top.map(\.id) == ["often", "tie-new", "tie-old", "guest", "rare"])
        #expect(Discography.topTracks(of: alpha, in: tracks, limit: 2).map(\.id) == ["often", "tie-new"])
    }
}

