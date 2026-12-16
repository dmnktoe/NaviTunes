import Foundation
import Testing
@testable import LibraryStore

private func track(
    _ id: String, _ title: String, artist: String = "Artist", album: String = "Album", albumID: String? = "al1",
    year: Int = 2000, genre: String = "Rock", disc: Int = 1, number: Int = 0, duration: Int = 200,
    bitRate: Int = 320, size: Int = 1000, cover: String? = "c1", path: String? = nil
) -> TrackRow {
    TrackRow(
        id: id, title: title, artist: artist, album: album, albumID: albumID, albumArtist: artist, albumArtistID: nil,
        genre: genre, year: year, trackNumber: number, discNumber: disc, duration: duration, size: size,
        suffix: "flac", bitRate: bitRate, coverArt: cover, path: path
    )
}

@Suite("M3U playlists")
struct M3UTests {
    // MARK: - Parsing

    @Test("Extended entries carry duration, artist and title")
    func parseExtended() {
        let entries = M3U.parse("#EXTM3U\n#EXTINF:215,The Alphas - Three\nThe Alphas/First/Three.flac\n")
        #expect(entries == [M3U.Entry(location: "The Alphas/First/Three.flac", duration: 215, artist: "The Alphas", title: "Three")])
    }

    @Test("Windows line endings, a byte order mark and blank lines")
    func parseWindowsFile() {
        let text = "\u{FEFF}#EXTM3U\r\n\r\n#EXTINF:100,A - One\r\nC:\\Music\\A\\One.mp3\r\n#EXTINF:-1,Two\r\nTwo.mp3\r\n"
        let entries = M3U.parse(text)
        #expect(entries.count == 2)
        #expect(entries[0] == M3U.Entry(location: "C:\\Music\\A\\One.mp3", duration: 100, artist: "A", title: "One"))
        #expect(entries[1] == M3U.Entry(location: "Two.mp3", duration: nil, artist: nil, title: "Two"))
    }

    @Test("A byte order mark in the bytes is skipped")
    func parseBytesWithBOM() {
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data("#EXTM3U\nA/B/c.flac\n".utf8))
        #expect(M3U.parse(data).map(\.location) == ["A/B/c.flac"])
    }

    @Test("Latin-1 files are read too")
    func parseLatin1() {
        // "Été.mp3" in Windows Latin-1.
        let data = Data([0xC9, 0x74, 0xE9, 0x2E, 0x6D, 0x70, 0x33, 0x0A])
        #expect(M3U.parse(data).map(\.location) == ["Été.mp3"])
    }

    @Test("Entries without #EXTINF, comments and file URLs")
    func parsePlain() {
        let text = "# just a comment\n/music/A/One.flac\n#EXTVLCOPT:foo\nfile:///music/A/Two%20Words.flac\n"
        let entries = M3U.parse(text)
        #expect(entries == [
            M3U.Entry(location: "/music/A/One.flac"),
            M3U.Entry(location: "/music/A/Two Words.flac"),
        ])
    }

    @Test("Attributes before the comma and a title containing commas")
    func parseAttributes() {
        let entries = M3U.parse("#EXTINF:61.6 tvg-id=\"x\",Artist - Title, Part 2\nx.mp3\n")
        #expect(entries == [M3U.Entry(location: "x.mp3", duration: 62, artist: "Artist", title: "Title, Part 2")])
    }

    // MARK: - Writing

    @Test("Writing produces extended M3U with the server path")
    func write() {
        let rows = [
            track("t1", "One", artist: "A", duration: 100, path: "A/Album/01 One.flac"),
            track("t2", "Two\nLines", artist: "B", duration: 200),
        ]
        let expected = "#EXTM3U\n#EXTINF:100,A - One\nA/Album/01 One.flac\n#EXTINF:200,B - Two Lines\nB/Album/Two Lines.flac\n"
        #expect(M3U.write(rows) == expected)
    }

    @Test("What is written reads back to the same tracks")
    func roundTrip() {
        let rows = [
            track("t1", "One", path: "A/Album/01 One.flac"),
            track("t2", "Two", path: "A/Album/02 Two.flac"),
            track("t1", "One", path: "A/Album/01 One.flac"),
        ]
        let match = M3U.match(M3U.parse(M3U.write(rows)), in: Array(rows.prefix(2)))
        #expect(match.trackIDs == ["t1", "t2", "t1"])
        #expect(match.unmatched.isEmpty)
    }

    // MARK: - Matching

    private let library = [
        track("t1", "One", artist: "The Alphas", duration: 100, path: "The Alphas/First/01 One.flac"),
        track("t2", "Two", artist: "The Alphas", duration: 110, path: "The Alphas/First/02 Two.flac"),
        track("t3", "Intro", artist: "The Alphas", album: "Second", albumID: "al2", duration: 60, path: "The Alphas/Second/01 Intro.flac"),
        track("t4", "Intro", artist: "Betas", album: "Debut", albumID: "al3", duration: 90, path: "Betas/Debut/01 Intro.flac"),
        track("t5", "Été", artist: "Céline", duration: 180, path: "Céline/Saisons/01 Été.mp3"),
    ]

    @Test("Exact paths match first")
    func matchExact() {
        let match = M3U.match([M3U.Entry(location: "The Alphas/First/02 Two.flac")], in: library)
        #expect(match.trackIDs == ["t2"])
    }

    @Test("Absolute, relative and Windows paths match by their trailing components")
    func matchSuffix() {
        let entries = [
            M3U.Entry(location: "/srv/music/The Alphas/First/01 One.flac"),
            M3U.Entry(location: "../First/02 Two.flac"),
            M3U.Entry(location: "D:\\Musik\\the alphas\\second\\01 intro.FLAC"),
            M3U.Entry(location: "./Debut/01 Intro.flac"),
        ]
        let match = M3U.match(entries, in: library)
        #expect(match.trackIDs == ["t1", "t2", "t3", "t4"])
        #expect(match.unmatched.isEmpty)
    }

    @Test("A file name alone that fits several tracks is decided by #EXTINF")
    func matchAmbiguousFileName() {
        let open = M3U.match([M3U.Entry(location: "01 Intro.flac")], in: library)
        #expect(open.trackIDs.isEmpty)
        let decided = M3U.match([M3U.Entry(location: "01 Intro.flac", duration: 91, artist: "Betas", title: "Intro")], in: library)
        #expect(decided.trackIDs == ["t4"])
    }

    @Test("Artist and title match with a duration tolerance of two seconds")
    func matchArtistTitle() {
        let entries = [
            M3U.Entry(location: "elsewhere/one.mp3", duration: 102, artist: "the alphas", title: "ONE"),
            M3U.Entry(location: "elsewhere/one.mp3", duration: 103, artist: "The Alphas", title: "One"),
            M3U.Entry(location: "x.mp3", duration: nil, artist: "Celine", title: "Ete"),
        ]
        let match = M3U.match(entries, in: library)
        #expect(match.trackIDs == ["t1", "t5"])
        #expect(match.unmatched == [entries[1]])
    }

    @Test("A title without an artist needs a matching duration")
    func matchTitleOnly() {
        let withDuration = M3U.match([M3U.Entry(location: "x.mp3", duration: 110, title: "Two")], in: library)
        #expect(withDuration.trackIDs == ["t2"])
        let without = M3U.match([M3U.Entry(location: "x.mp3", title: "Two")], in: library)
        #expect(without.trackIDs.isEmpty)
    }

    @Test("Unmatched entries are reported in file order")
    func unmatched() {
        let entries = [
            M3U.Entry(location: "nowhere/a.mp3"),
            M3U.Entry(location: "The Alphas/First/01 One.flac"),
            M3U.Entry(location: "nowhere/b.mp3", duration: 10, artist: "X", title: "Y"),
        ]
        let match = M3U.match(entries, in: library)
        #expect(match.trackIDs == ["t1"])
        #expect(match.unmatched.map(\.location) == ["nowhere/a.mp3", "nowhere/b.mp3"])
    }

    @Test("Synced rows carry the server path")
    func rowsCarryPath() async throws {
        let harness = try Harness()
        try await harness.sync()
        let rows = try await harness.library.trackRows()
        let three = try #require(rows.first { $0.id == "t3" })
        #expect(three.path == "The Alphas/First/Three.flac")
    }
}

@Suite("Duplicates")
struct DuplicatesTests {
    @Test("Same title and artist within two seconds form a group, best quality first")
    func groups() {
        let tracks = [
            track("a", "Song", duration: 200, bitRate: 128),
            track("b", "song ", duration: 202, bitRate: 900),
            track("c", "Sóng", artist: "ARTIST", duration: 201, bitRate: 320),
            track("d", "Song", duration: 260),
            track("e", "Other", duration: 200),
        ]
        let groups = Duplicates.groups(in: tracks)
        #expect(groups.count == 1)
        #expect(groups.first?.tracks.map(\.id) == ["b", "c", "a"])
    }

    @Test("Durations are measured from the shortest track, not chained")
    func noChaining() {
        let tracks = [
            track("a", "Song", duration: 200),
            track("b", "Song", duration: 202),
            track("c", "Song", duration: 204),
            track("d", "Song", duration: 205),
        ]
        let groups = Duplicates.groups(in: tracks)
        #expect(groups.map { Set($0.tracks.map(\.id)) } == [["a", "b"], ["c", "d"]])
    }

    @Test("“Same album only” leaves out copies on other albums")
    func sameAlbumOnly() {
        let tracks = [
            track("a", "Song", albumID: "al1"),
            track("b", "Song", albumID: "al1"),
            track("c", "Song", albumID: "al2"),
        ]
        #expect(Duplicates.groups(in: tracks).first?.tracks.count == 3)
        #expect(Duplicates.groups(in: tracks, sameAlbumOnly: true).map { Set($0.tracks.map(\.id)) } == [["a", "b"]])
    }

    @Test("Different artists and empty titles are not duplicates")
    func notDuplicates() {
        let tracks = [
            track("a", "Song", artist: "One"),
            track("b", "Song", artist: "Two"),
            track("c", ""),
            track("d", ""),
        ]
        #expect(Duplicates.groups(in: tracks).isEmpty)
    }
}

@Suite("Library gaps")
struct LibraryGapsTests {
    @Test("Missing track numbers per disc")
    func missingNumbers() throws {
        let tracks = [
            track("1", "A", disc: 1, number: 1),
            track("2", "B", disc: 1, number: 2),
            track("3", "C", disc: 1, number: 5),
            track("4", "D", disc: 2, number: 1),
            track("5", "E", disc: 2, number: 2),
        ]
        let gaps = LibraryGaps.find(in: tracks)
        #expect(gaps.missingTracks.count == 1)
        let disc = try #require(gaps.missingTracks.first)
        #expect(disc.disc == 1)
        #expect(disc.missing == [3, 4])
        #expect(disc.highest == 5)
        #expect(disc.trackIDs == ["1", "2", "3"])
    }

    @Test("Albums without track numbers or complete ones have no gaps")
    func noMissingNumbers() {
        let tracks = [
            track("1", "A", albumID: "x", number: 0),
            track("2", "B", albumID: "x", number: 0),
            track("3", "C", albumID: "y", number: 1),
            track("4", "D", albumID: "y", number: 2),
            // A duplicate number doesn't hide a hole.
            track("5", "E", albumID: "z", number: 1),
            track("6", "F", albumID: "z", number: 1),
            track("7", "G", albumID: "z", number: 3),
        ]
        let gaps = LibraryGaps.find(in: tracks)
        #expect(gaps.missingTracks.map(\.albumID) == ["z"])
        #expect(gaps.missingTracks.first?.missing == [2])
    }

    @Test("Tracks without genre, year or cover, grouped by album")
    func missingDetails() {
        let tracks = [
            track("1", "A", albumID: "al1", genre: ""),
            track("2", "B", albumID: "al1", year: 0),
            track("3", "C", albumID: "al2", cover: nil),
            track("4", "D", albumID: "al2", cover: ""),
            track("5", "E", albumID: "al3"),
        ]
        let gaps = LibraryGaps.find(in: tracks)
        #expect(gaps.withoutGenre.map { $0.tracks.map(\.id) } == [["1"]])
        #expect(gaps.withoutYear.map { $0.tracks.map(\.id) } == [["2"]])
        #expect(gaps.withoutCover.map { $0.tracks.map(\.id) } == [["3", "4"]])
        #expect(!gaps.isEmpty)
        #expect(LibraryGaps.find(in: [track("5", "E")]).isEmpty)
    }
}
