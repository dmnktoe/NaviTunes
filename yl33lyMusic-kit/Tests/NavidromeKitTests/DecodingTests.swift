import Foundation
import Testing
@testable import NavidromeKit

@Suite("Decoding responses")
struct DecodingTests {
    @Test func ping() async throws {
        let (client, _) = try TestServer.client(fixture: "ping")
        let info = try await client.ping()
        #expect(info.isNavidrome)
        #expect(info.isOpenSubsonic)
        #expect(info.apiVersion == "1.16.1")
        #expect(info.serverVersion?.hasPrefix("0.65") == true)
    }

    @Test func openSubsonicExtensions() async throws {
        let (client, _) = try TestServer.client(fixture: "getOpenSubsonicExtensions")
        let extensions = try await client.openSubsonicExtensions()
        #expect(extensions.supports("formPost"))
        #expect(extensions.supports("transcodeOffset"))
        #expect(extensions.supports("songLyrics", version: 2))
        #expect(!extensions.supports("songLyrics", version: 99))
        #expect(!extensions.supports("gibtEsNicht"))
    }

    @Test func musicFolders() async throws {
        let (client, _) = try TestServer.client(fixture: "getMusicFolders")
        let folders = try await client.musicFolders()
        #expect(folders.map(\.id) == ["1"], "Numeric IDs become strings")
        #expect(folders.first?.name == "Music Library")
    }

    @Test func scanStatus() async throws {
        let (client, _) = try TestServer.client(fixture: "getScanStatus")
        let status = try await client.scanStatus()
        #expect(!status.isScanning)
        #expect(status.count == 30)
        #expect(status.lastScan != nil)
    }

    @Test func artists() async throws {
        let (client, _) = try TestServer.client(fixture: "getArtists")
        let index = try await client.artists()
        #expect(index.ignoredArticles.contains("The"))
        #expect(index.sections.map(\.name) == ["A", "D", "K", "U", "V"])
        #expect(index.artists.map(\.name) == [
            "Anna Log", "Die Sinuswellen", "Kollektiv Rauschen", "Ünïcödé Ärger", "Various Artists",
        ])

        let sinuswellen = try #require(index.artists.first { $0.name == "Die Sinuswellen" })
        #expect(sinuswellen.albumCount == 3)
        #expect(sinuswellen.isStarred)
        #expect(sinuswellen.isAlbumArtist)
        #expect(sinuswellen.sortName == "die sinuswellen")
        #expect(sinuswellen.musicBrainzID == nil, "Empty strings become nil")
    }

    @Test func artist() async throws {
        let (client, transport) = try TestServer.client(fixture: "getArtist")
        let detail = try await client.artist(id: "kuenstler-1")
        #expect(transport.recorded.first?.parameters["id"] == ["kuenstler-1"])
        #expect(detail.artist.name == "Die Sinuswellen")
        #expect(Set(detail.albums.map(\.name)) == ["Erste Schwingung", "Zweite Schwingung", "Ohne Pause"])
    }

    @Test func album() async throws {
        let (client, _) = try TestServer.client(fixture: "getAlbum")
        let detail = try await client.album(id: "x")
        let album = detail.album

        #expect(album.name == "Erste Schwingung")
        #expect(album.artist == "Die Sinuswellen")
        #expect(album.artistID != nil)
        #expect(album.artists.map(\.name) == ["Die Sinuswellen"])
        #expect(album.songCount == 5)
        #expect(album.duration == 40)
        #expect(album.year == 2009)
        #expect(album.genres == ["Electronic"])
        #expect(album.coverArt?.hasPrefix("al-") == true)
        #expect(album.isStarred)
        #expect(album.userRating == nil, "0 means not rated")
        #expect(!album.isCompilation)
        #expect(album.originalReleaseDate == nil, "{} becomes nil")
        #expect(album.version == nil)
        #expect(album.created != nil)

        #expect(detail.songs.map(\.title) == ["Kammerton", "Oktave", "Quinte", "Terz", "Grundton"])
        #expect(detail.songs.map(\.track) == [1, 2, 3, 4, 5])

        let song = try #require(detail.songs.first)
        #expect(song.album == "Erste Schwingung")
        #expect(song.albumID == album.id)
        #expect(song.artist == "Die Sinuswellen")
        #expect(song.albumArtist == "Die Sinuswellen")
        #expect(song.duration == 8)
        #expect(song.suffix == "flac")
        #expect(song.contentType == "audio/flac")
        #expect(song.samplingRate == 44100)
        #expect(song.channelCount == 2)
        #expect(song.size ?? 0 > 100_000)
        #expect(song.discNumber == 1)
        #expect(song.userRating == 4)
        #expect(song.isStarred)
        #expect(song.bpm == nil)
        #expect(song.comment == nil)
        #expect(song.composer == nil)
        #expect(!song.isExplicit)
        #expect(song.replayGain?.trackGain == -6.5)
        #expect(song.replayGain?.albumGain == -5)
        #expect(song.replayGain?.trackPeak == 0.988)
    }

    @Test("Multiple discs, special characters and split genres")
    func multiDiscAlbum() async throws {
        let (client, _) = try TestServer.client(fixture: "getAlbum-multidisc")
        let detail = try await client.album(id: "x")
        #expect(detail.album.name == "Größe & Maße +1")
        #expect(detail.album.artist == "Ünïcödé Ärger")
        #expect(detail.album.genres == ["Hip-Hop", "Rap"])
        #expect(detail.songs.map(\.discNumber) == [1, 1, 2, 2])
        #expect(detail.songs.map(\.title) == ["Straße & Weg", "100% Öl?", "C++ (Remix)", "Ende; Aus"])
        #expect(detail.songs.allSatisfy { $0.replayGain == nil }, "Empty replayGain object becomes nil")
    }

    @Test func compilation() async throws {
        let (client, _) = try TestServer.client(fixture: "getAlbum-compilation")
        let detail = try await client.album(id: "x")
        #expect(detail.album.isCompilation)
        #expect(detail.album.artist == "Various Artists")
        #expect(detail.songs.map(\.artist) == ["Die Sinuswellen", "Anna Log", "Kollektiv Rauschen", "Frau Frequenz"])
        #expect(detail.songs.allSatisfy { $0.albumArtist == "Various Artists" })
        #expect(detail.songs.allSatisfy { $0.suffix == "mp3" })
    }

    @Test func song() async throws {
        let (client, _) = try TestServer.client(fixture: "getSong")
        let song = try await client.song(id: "x")
        #expect(song.title == "Kammerton")
        #expect(song.year == 2009)
        #expect(song.isrc.isEmpty)
    }

    @Test("A song credited to several artists, one of them a remixer")
    func songWithSeveralArtists() async throws {
        let (client, _) = try TestServer.client(fixture: "getSong-several-artists")
        let song = try await client.song(id: "x")
        #expect(song.title == "Grundton (Obertöne Remix)")
        #expect(song.artist == "Die Sinuswellen ft. Kammerchor")
        #expect(song.artistID == "0sws2AITGhyydK1xokU4sx")
        #expect(song.artists.map(\.name) == ["Die Sinuswellen", "Kammerchor", "Obertöne"])
        #expect(song.artists.map(\.id) == ["0sws2AITGhyydK1xokU4sx", "7MZZeoPGCtb8TK1ioQMc5a", "1ocd53cH981kh4fdbGuaXm"])
        #expect(song.albumArtist == "Die Sinuswellen")
        #expect(song.albumArtists.map(\.id) == ["0sws2AITGhyydK1xokU4sx"])
    }

    @Test func albumList() async throws {
        let (client, _) = try TestServer.client(fixture: "getAlbumList2")
        let albums = try await client.albumList(.alphabeticalByName)
        #expect(albums.map(\.name) == [
            "Bandsalat", "Erste Schwingung", "Größe & Maße +1", "Ohne Pause",
            "Testbild Hits", "Weißes Album", "Zweite Schwingung",
        ])
        #expect(albums.map(\.songCount).reduce(0, +) == 30)
    }

    @Test("Past the last page the album list is empty")
    func albumListEnd() async throws {
        let (client, _) = try TestServer.client(fixture: "getAlbumList2-empty")
        #expect(try await client.albumList(.alphabeticalByName, offset: 500).isEmpty)
    }

    @Test func genres() async throws {
        let (client, _) = try TestServer.client(fixture: "getGenres")
        let genres = try await client.genres()
        #expect(genres.count == 6)
        let electronic = try #require(genres.first { $0.name == "Electronic" })
        #expect(electronic.songCount == 13)
        #expect(electronic.albumCount == 3)
    }

    @Test func search() async throws {
        let (client, _) = try TestServer.client(fixture: "search3")
        let result = try await client.search("schwing")
        #expect(Set(result.albums.map(\.name)) == ["Erste Schwingung", "Zweite Schwingung"])
        #expect(!result.isEmpty)
    }

    @Test("Empty search text returns the whole library")
    func searchAllSongs() async throws {
        let (client, _) = try TestServer.client(fixture: "search3-all-songs")
        let result = try await client.search("", artistCount: 0, albumCount: 0, songCount: 500)
        #expect(result.songs.count == 30)
        #expect(Set(result.songs.compactMap(\.suffix)) == ["flac", "mp3", "m4a", "opus"])
        #expect(Set(result.songs.map(\.id)).count == 30)
    }

    @Test("Search without results")
    func searchEmpty() async throws {
        let (client, _) = try TestServer.client(fixture: "search3-empty")
        #expect(try await client.search("gibtesnicht").isEmpty)
    }

    @Test func starred() async throws {
        let (client, _) = try TestServer.client(fixture: "getStarred2")
        let starred = try await client.starred()
        #expect(starred.artists.map(\.name) == ["Die Sinuswellen"])
        #expect(starred.albums.map(\.name) == ["Erste Schwingung"])
        #expect(starred.songs.map(\.title) == ["Kammerton"])
    }

    @Test func randomAndSimilarSongs() async throws {
        let (random, _) = try TestServer.client(fixture: "getRandomSongs")
        #expect(try await random.randomSongs(size: 3).count == 3)

        let (similar, _) = try TestServer.client(fixture: "getSimilarSongs2")
        #expect(try await !similar.similarSongs(id: "x").isEmpty)
    }

    @Test func playlists() async throws {
        let (client, _) = try TestServer.client(fixture: "getPlaylists")
        let playlists = try await client.playlists()
        let playlist = try #require(playlists.first)
        #expect(playlists.count == 1)
        #expect(playlist.name == "Fixture-Liste")
        #expect(playlist.comment == "Für die Tests")
        #expect(playlist.owner == "admin")
        #expect(playlist.songCount == 3)
        #expect(playlist.duration == 24)
        #expect(!playlist.isPublic)
        #expect(!playlist.isReadOnly)
        #expect(playlist.changed != nil)
    }

    @Test func playlist() async throws {
        let (client, _) = try TestServer.client(fixture: "getPlaylist")
        let detail = try await client.playlist(id: "x")
        #expect(detail.playlist.name == "Fixture-Liste")
        #expect(detail.songs.map(\.title) == ["Kammerton", "Oktave", "Quinte"])
    }

    @Test func playQueue() async throws {
        let (client, _) = try TestServer.client(fixture: "getPlayQueue")
        let queue = try #require(try await client.playQueue())
        #expect(queue.songs.map(\.title) == ["Kammerton", "Oktave", "Quinte"])
        #expect(queue.currentSongID == queue.songs[1].id)
        #expect(queue.positionMilliseconds == 1234)
        #expect(queue.changedBy == "yl33lyMusicFixtures")
    }

    @Test("No saved play queue")
    func noPlayQueue() async throws {
        let (client, _) = try TestServer.client(fixture: "ping")
        #expect(try await client.playQueue() == nil)
    }

    @Test("Empty lists: lyrics and radio stations")
    func emptyLists() async throws {
        let (lyrics, _) = try TestServer.client(fixture: "getLyricsBySongId")
        #expect(try await lyrics.lyrics(songID: "x").isEmpty)

        let (radio, _) = try TestServer.client(fixture: "getInternetRadioStations")
        #expect(try await radio.internetRadioStations().isEmpty)
    }

    @Test("Synced lyrics")
    func syncedLyrics() async throws {
        let json = """
        {"subsonic-response": {"status": "ok", "version": "1.16.1", "lyricsList": {"structuredLyrics": [
          {"lang": "deu", "synced": true, "offset": -100, "displayTitle": "Kammerton",
           "line": [{"start": 0, "value": "La"}, {"start": 1500, "value": "Lala"}]},
          {"lang": "xxx", "synced": false, "line": [{"value": "No timing"}]}
        ]}}}
        """
        let (client, _) = TestServer.client { _ in .init(data: Data(json.utf8)) }
        let lyrics = try await client.lyrics(songID: "x")
        #expect(lyrics.count == 2)
        #expect(lyrics[0].isSynced)
        #expect(lyrics[0].offset == -100)
        #expect(lyrics[0].lines.map(\.start) == [0, 1500])
        #expect(lyrics[1].lines.first?.start == nil)
        #expect(lyrics[1].lines.first?.value == "No timing")
    }
}

@Suite("Dates")
struct DateTests {
    private func utc(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar.date(from: DateComponents(
            year: year, month: month, day: day, hour: hour, minute: minute, second: second
        ))!
    }

    @Test("Microseconds with time zone offset (Navidrome)")
    func microsecondsWithOffset() throws {
        let date = try #require(SubsonicDate.parse("2026-12-11T02:50:53.664398+01:00"))
        #expect(abs(date.timeIntervalSince(utc(2026, 12, 11, 1, 50, 53)) - 0.664398) < 0.0001)
    }

    @Test("Odd number of fractional digits")
    func oddFractionDigits() throws {
        let date = try #require(SubsonicDate.parse("2026-12-11T02:51:34.59134+01:00"))
        #expect(abs(date.timeIntervalSince(utc(2026, 12, 11, 1, 51, 34)) - 0.59134) < 0.0001)
    }

    @Test("UTC with and without fractional digits", arguments: [
        "2024-01-02T03:04:05Z",
        "2024-01-02T03:04:05.000Z",
        "2024-01-02T03:04:05.000000000Z",
        "2024-01-02T04:04:05+01:00",
        "2024-01-01T22:04:05-05:00",
    ])
    func utcVariants(text: String) throws {
        let date = try #require(SubsonicDate.parse(text))
        #expect(date == utc(2024, 1, 2, 3, 4, 5))
    }

    @Test("Nanoseconds")
    func nanoseconds() throws {
        let date = try #require(SubsonicDate.parse("2024-01-02T03:04:05.123456789Z"))
        #expect(abs(date.timeIntervalSince(utc(2024, 1, 2, 3, 4, 5)) - 0.123456789) < 0.0001)
    }

    @Test("Nonsense yields nil", arguments: ["", "yesterday", "2024-13-45", "12:00"])
    func invalid(text: String) {
        #expect(SubsonicDate.parse(text) == nil)
    }
}

