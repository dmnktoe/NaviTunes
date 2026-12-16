import Foundation
import Testing
@testable import NavidromeKit

/// Tests gegen den laufenden Testserver (`DevServer/run.sh`).
/// Laufen nur, wenn die Variablen aus `DevServer/dev.env` gesetzt sind:
///
///     set -a; source DevServer/dev.env; set +a; swift test --package-path Packages/NavidromeKit
@Suite("Testserver", .serialized, .enabled(if: LiveServer.configuration != nil))
struct LiveServerTests {
    let client: SubsonicClient

    init() throws {
        client = SubsonicClient(configuration: try #require(LiveServer.configuration))
    }

    @Test func pingAndExtensions() async throws {
        let info = try await client.ping()
        #expect(info.isNavidrome)
        #expect(info.isOpenSubsonic)
        #expect(try await client.openSubsonicExtensions().supports("formPost"))
    }

    @Test("Falsches Passwort wird erkannt")
    func wrongPassword() async throws {
        var configuration = try #require(LiveServer.configuration)
        configuration.credentials = .password(username: "admin", password: "falsch")
        let error = try await #require(throws: NavidromeError.self) {
            try await SubsonicClient(configuration: configuration).ping()
        }
        #expect(error.isAuthenticationFailure)
    }

    @Test("Server nicht erreichbar")
    func unreachable() async throws {
        let configuration = ServerConfiguration(
            baseURL: URL(string: "http://127.0.0.1:9")!, username: "admin", password: "x"
        )
        let error = try await #require(throws: NavidromeError.self) {
            try await SubsonicClient(configuration: configuration).ping()
        }
        #expect(error.isConnectivityProblem)
    }

    @Test("Ganze Mediathek seitenweise laden")
    func paging() async throws {
        var albums: [Album] = []
        while true {
            let page = try await client.albumList(.alphabeticalByName, size: 3, offset: albums.count)
            if page.isEmpty { break }
            albums += page
        }
        #expect(albums.count == 7)
        #expect(Set(albums.map(\.id)).count == 7)

        var songs: [Song] = []
        while true {
            let page = try await client.search("", artistCount: 0, albumCount: 0, songCount: 8, songOffset: songs.count)
            if page.songs.isEmpty { break }
            songs += page.songs
        }
        #expect(songs.count == 30)
        #expect(Set(songs.map(\.id)).count == 30)

        let artists = try await client.artists().artists
        #expect(artists.contains { $0.name == "Ünïcödé Ärger" })
    }

    @Test("Suche mit Sonderzeichen")
    func searchSpecialCharacters() async throws {
        #expect(try await client.search("Straße & Weg").songs.map(\.title) == ["Straße & Weg"])
        #expect(try await client.search("C++").songs.map(\.title) == ["C++ (Remix)"])
        #expect(try await client.search("Größe").albums.map(\.name) == ["Größe & Maße +1"])
    }

    @Test("Favorit setzen und entfernen, Bewertung setzen und entfernen")
    func starAndRate() async throws {
        let song = try await song(titled: "Teil 4")
        #expect(!song.isStarred)

        try await client.star(songIDs: [song.id])
        try await client.setRating(id: song.id, rating: 5)
        var updated = try await client.song(id: song.id)
        #expect(updated.isStarred)
        #expect(updated.userRating == 5)
        #expect(try await client.starred().songs.contains { $0.id == song.id })

        try await client.unstar(songIDs: [song.id])
        try await client.setRating(id: song.id, rating: 0)
        updated = try await client.song(id: song.id)
        #expect(!updated.isStarred)
        #expect(updated.userRating == nil)
    }

    @Test("Wiedergabeliste anlegen, ändern, umsortieren, löschen")
    func playlistLifecycle() async throws {
        let album = try await album(named: "Bandsalat")
        let ids = album.songs.map(\.id)
        let name = "Live-Test \(UUID().uuidString.prefix(8))"

        let created = try await client.createPlaylist(name: name, songIDs: Array(ids.prefix(3)))
        let id = created.playlist.id
        #expect(created.playlist.name == name)

        do {
            try await client.updatePlaylist(
                id: id, name: name + " (neu)", comment: "Kommentar & mehr",
                addingSongIDs: [ids[3]], removingIndexes: [0]
            )
            var detail = try await client.playlist(id: id)
            #expect(detail.playlist.name == name + " (neu)")
            #expect(detail.playlist.comment == "Kommentar & mehr")
            #expect(detail.songs.map(\.id) == [ids[1], ids[2], ids[3]])

            let reversed = Array(ids.reversed())
            try await client.replacePlaylistSongs(id: id, songIDs: reversed)
            detail = try await client.playlist(id: id)
            #expect(detail.songs.map(\.id) == reversed)
            #expect(try await client.playlists().contains { $0.id == id })
        } catch {
            try? await client.deletePlaylist(id: id)
            throw error
        }

        try await client.deletePlaylist(id: id)
        #expect(try await !client.playlists().contains { $0.id == id })
    }

    @Test("Warteschlange speichern und lesen")
    func playQueueRoundTrip() async throws {
        let before = try await client.playQueue()
        let album = try await album(named: "Ohne Pause")
        let ids = album.songs.map(\.id)

        try await client.savePlayQueue(songIDs: ids, currentSongID: ids[2], positionMilliseconds: 4321)
        let queue = try #require(try await client.playQueue())
        #expect(queue.songs.map(\.id) == ids)
        #expect(queue.currentSongID == ids[2])
        #expect(queue.positionMilliseconds == 4321)
        #expect(queue.changedBy == "NaviTunes")

        // Ausgangszustand wiederherstellen, damit die Fixtures reproduzierbar bleiben.
        if let before {
            try await client.savePlayQueue(
                songIDs: before.songs.map(\.id),
                currentSongID: before.currentSongID,
                positionMilliseconds: before.positionMilliseconds
            )
        }
    }

    @Test("„Läuft gerade“ melden")
    func nowPlaying() async throws {
        let song = try await song(titled: "Teil 1")
        try await client.scrobble(songID: song.id, submission: false)
    }

    @Test("Cover laden, in Originalgröße und verkleinert")
    func coverArt() async throws {
        let album = try await album(named: "Bandsalat").album
        let coverID = try #require(album.coverArt)

        let original = try await client.coverArt(id: coverID)
        let small = try await client.coverArt(id: coverID, size: 64)
        #expect(original.count > 1000)
        #expect(small.count < original.count)

        let error = try await #require(throws: NavidromeError.self) {
            try await client.coverArt(id: "al-gibt-es-nicht")
        }
        guard case .api(let apiError) = error else {
            Issue.record("Erwartet: .api, bekommen: \(error)")
            return
        }
        #expect(apiError.kind == .notFound)
    }

    @Test("Originaldatei streamen (FLAC)")
    func streamOriginal() async throws {
        let song = try await song(titled: "Kammerton")
        let (data, response) = try await URLSession.shared.data(from: client.streamURL(songID: song.id))
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(data.prefix(4) == Data("fLaC".utf8))
        #expect(Int64(data.count) == song.size)
    }

    @Test("Teilabruf per Range (zum Spulen in der Originaldatei)")
    func streamRange() async throws {
        let song = try await song(titled: "Kammerton")
        var request = URLRequest(url: client.streamURL(songID: song.id))
        request.setValue("bytes=1000-1999", forHTTPHeaderField: "Range")
        let (data, response) = try await URLSession.shared.data(for: request)
        #expect((response as? HTTPURLResponse)?.statusCode == 206)
        #expect(data.count == 1000)
    }

    @Test("Opus-Titel vom Server nach MP3 umwandeln lassen")
    func streamTranscoded() async throws {
        let song = try await song(titled: "Stille I")
        #expect(song.suffix == "opus")
        let url = client.streamURL(songID: song.id, format: .transcoded("mp3"), maxBitRate: 192)
        let (data, response) = try await URLSession.shared.data(from: url)
        let http = try #require(response as? HTTPURLResponse)
        #expect(http.statusCode == 200)
        #expect(http.value(forHTTPHeaderField: "Content-Type") == "audio/mpeg")
        #expect(data.count > 10_000)
    }

    // MARK: - Helfer

    private func song(titled title: String) async throws -> Song {
        try #require(try await client.search(title, artistCount: 0, albumCount: 0).songs.first { $0.title == title })
    }

    private func album(named name: String) async throws -> AlbumDetail {
        let album = try #require(try await client.search(name, artistCount: 0, songCount: 0).albums.first { $0.name == name })
        return try await client.album(id: album.id)
    }
}

enum LiveServer {
    static let configuration: ServerConfiguration? = {
        let environment = ProcessInfo.processInfo.environment
        guard let urlText = environment["NAVIDROME_TEST_URL"], let url = URL(string: urlText),
              let user = environment["NAVIDROME_TEST_USER"],
              let password = environment["NAVIDROME_TEST_PASSWORD"]
        else { return nil }
        return ServerConfiguration(baseURL: url, username: user, password: password)
    }()
}
