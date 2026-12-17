import Foundation
import Testing
@testable import LibraryStore

@Suite("Library search")
struct LibrarySearchTests {
    private func track(
        _ id: String, _ title: String, artist: String = "Someone", album: String = "Record", albumID: String? = "al1",
        plays: Int = 0
    ) -> TrackRow {
        TrackRow(
            id: id, title: title, artist: artist, album: album, albumID: albumID,
            albumArtist: artist, albumArtistID: nil, playCount: plays
        )
    }

    private func album(_ id: String, _ name: String, artist: String, artistID: String? = nil) -> AlbumRow {
        AlbumRow(id: id, name: name, artist: artist, artistID: artistID)
    }

    @Test("An empty query finds nothing")
    func emptyQuery() {
        let found = LibrarySearch.results(for: "   ", tracks: [track("t1", "Love")], albums: [])
        #expect(found.isEmpty)
        #expect(found.top == nil)
    }

    @Test("Exact titles come before prefixes, word starts and other matches")
    func titleRanking() {
        let tracks = [
            track("contains", "Glove Box"),
            track("word", "Crazy Love"),
            track("prefix", "Lovesong"),
            track("exact", "Love"),
            track("elsewhere", "Untitled", album: "Love Letters")
        ]
        let found = LibrarySearch.results(for: "love", tracks: tracks, albums: [])
        #expect(found.tracks.map(\.id) == ["exact", "prefix", "word", "contains", "elsewhere"])
    }

    @Test("A word after punctuation counts as a word start")
    func punctuationWordStart() {
        let tracks = [track("inside", "Olive"), track("bracket", "Song (Live)")]
        let found = LibrarySearch.results(for: "live", tracks: tracks, albums: [])
        #expect(found.tracks.map(\.id) == ["bracket", "inside"])
    }

    @Test("Play counts order songs that match equally well")
    func playCountTieBreak() {
        let tracks = [track("rare", "Home", plays: 1), track("loved", "Home", plays: 40), track("never", "Home")]
        let found = LibrarySearch.results(for: "home", tracks: tracks, albums: [])
        #expect(found.tracks.map(\.id) == ["loved", "rare", "never"])
    }

    @Test("Case and diacritics are ignored, and every word must match somewhere")
    func foldingAndWords() {
        let tracks = [
            track("t1", "Jóga", artist: "Björk"),
            track("t2", "Joga", artist: "Someone Else")
        ]
        #expect(LibrarySearch.results(for: "BJORK joga", tracks: tracks, albums: []).tracks.map(\.id) == ["t1"])
        #expect(LibrarySearch.results(for: "joga", tracks: tracks, albums: []).tracks.count == 2)
    }

    @Test("Artists come from album artists, once each, with their album count")
    func artists() {
        let albums = [
            album("al1", "Debut", artist: "Björk", artistID: "ar1"),
            album("al2", "Post", artist: "Björk", artistID: "ar1"),
            album("al3", "Bjork Tribute", artist: "Various Artists", artistID: "ar2"),
            album("al4", "Nameless", artist: "")
        ]
        let found = LibrarySearch.results(for: "bjork", tracks: [], albums: albums)
        #expect(found.artists == [LibrarySearch.Artist(id: "ar1", name: "Björk", albumCount: 2)])
        #expect(found.albums.map(\.id) == ["al3", "al1", "al2"])
    }

    @Test("Albums that match equally well are ordered by how often their songs were played")
    func albumPlays() {
        let albums = [album("quiet", "Blue", artist: "A"), album("busy", "Blue", artist: "B")]
        let tracks = [
            track("t1", "One", albumID: "quiet", plays: 2),
            track("t2", "Two", albumID: "busy", plays: 9)
        ]
        let found = LibrarySearch.results(for: "blue", tracks: tracks, albums: albums)
        #expect(found.albums.map(\.id) == ["busy", "quiet"])
    }

    @Test("Playlists match by name")
    func playlists() {
        let playlists = [
            LibrarySearch.Playlist(id: "p1", name: "Road Trip"),
            LibrarySearch.Playlist(id: "p2", name: "Trip-Hop Evenings"),
            LibrarySearch.Playlist(id: "p3", name: "Workout")
        ]
        let found = LibrarySearch.results(for: "trip", tracks: [], albums: [], playlists: playlists)
        #expect(found.playlists.map(\.id) == ["p2", "p1"])
        #expect(found.top == .playlist(playlists[1]))
    }

    @Test("The top result is the best match, an artist first when matches are equally good")
    func topResult() {
        let albums = [album("al1", "Heroes", artist: "Bowie", artistID: "ar1")]
        let tracks = [track("t1", "Bowie Blues", album: "Heroes"), track("t2", "Heroes", album: "Heroes")]

        let bowie = LibrarySearch.results(for: "bowie", tracks: tracks, albums: albums)
        #expect(bowie.top == .artist(LibrarySearch.Artist(id: "ar1", name: "Bowie", albumCount: 1)))

        let heroes = LibrarySearch.results(for: "heroes", tracks: tracks, albums: albums)
        #expect(heroes.top == .album(albums[0]))

        let blues = LibrarySearch.results(for: "blues", tracks: tracks, albums: albums)
        #expect(blues.top == .track(tracks[0]))
    }
}
