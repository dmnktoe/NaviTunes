import Foundation
import NavidromeKit
import SwiftData
import Synchronization
import Testing
@testable import LibraryStore

// Läuft nur gegen den lokalen Testserver (DevServer/run.sh), wenn dessen Zugangsdaten in der
// Umgebung stehen: `set -a; source DevServer/dev.env; set +a; swift test --filter LiveServerTests`

private enum LiveServer {
    static let environment = ProcessInfo.processInfo.environment

    static var configuration: ServerConfiguration? {
        guard
            let address = environment["NAVIDROME_TEST_URL"],
            let url = ServerConfiguration.normalizedBaseURL(from: address),
            let user = environment["NAVIDROME_TEST_USER"],
            let password = environment["NAVIDROME_TEST_PASSWORD"]
        else { return nil }
        return ServerConfiguration(baseURL: url, username: user, password: password)
    }

    static var isAvailable: Bool { configuration != nil }
}

/// Reicht Anfragen an den echten Server durch und zählt sie.
private final class CountingTransport: HTTPTransport {
    private let endpoints = Mutex<[String]>([])

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let endpoint = request.url?.deletingPathExtension().lastPathComponent ?? ""
        endpoints.withLock { $0.append(endpoint) }
        return try await SubsonicClient.defaultSession.send(request)
    }

    func count(of endpoint: String) -> Int {
        endpoints.withLock { $0.count { $0 == endpoint } }
    }

    func reset() {
        endpoints.withLock { $0 = [] }
    }
}

private final class LiveHarness: Sendable {
    let transport = CountingTransport()
    let client: SubsonicClient
    let root: URL
    let location: LibraryLocation
    let library: Library

    init(pageSize: Int = 500) throws {
        let configuration = try #require(LiveServer.configuration)
        client = SubsonicClient(configuration: configuration, transport: transport)
        root = URL.temporaryDirectory.appending(path: "NaviTunesLive-\(UUID().uuidString)")
        location = LibraryLocation(configuration: configuration, root: root)
        library = try Library(location: location, pageSize: pageSize)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    func fetch<Model: PersistentModel>(_ descriptor: FetchDescriptor<Model> = FetchDescriptor<Model>()) throws -> [Model] {
        try ModelContext(library.container).fetch(descriptor)
    }
}

@Suite("Testserver", .serialized, .enabled(if: LiveServer.isAvailable))
struct LiveServerTests {
    @Test("Erster Abgleich spiegelt die Test-Mediathek vollständig")
    func initialSync() async throws {
        let harness = try LiveHarness(pageSize: 7)  // kleine Seiten, damit wirklich geblättert wird
        let summary = try await harness.library.synchronize(using: harness.client)

        #expect(summary.didSyncLibrary)
        #expect(summary.tracks.added == 30)
        #expect(summary.albums.added == 7)

        let tracks: [LibraryTrack] = try harness.fetch()
        let albums: [LibraryAlbum] = try harness.fetch()
        let artists: [LibraryArtist] = try harness.fetch()
        #expect(tracks.count == 30)
        #expect(Set(albums.map(\.name)) == [
            "Erste Schwingung", "Zweite Schwingung", "Bandsalat", "Weißes Album",
            "Testbild Hits", "Größe & Maße +1", "Ohne Pause",
        ])
        #expect(artists.map(\.name).contains("Die Sinuswellen"))
        #expect(artists.map(\.name).contains("Ünïcödé Ärger"))

        // Jeder Titel gehört zu einem gespiegelten Album und hat dessen Cover.
        let albumsByID = Dictionary(uniqueKeysWithValues: albums.map { ($0.id, $0) })
        for track in tracks {
            let album = try #require(track.albumID.flatMap { albumsByID[$0] }, "\(track.title) ohne Album")
            #expect(track.coverArt == album.coverArt)
            #expect(track.albumSortName == album.sortName)
            #expect(track.duration > 0)
            #expect(track.size > 0)
            #expect(!track.suffix.isEmpty)
            #expect(!track.sortTitle.isEmpty)
        }
        for album in albums {
            #expect(album.songCount == tracks.count { $0.albumID == album.id }, "\(album.name)")
        }

        // Formate der Test-Mediathek
        #expect(Set(tracks.map(\.suffix)) == ["flac", "mp3", "m4a", "opus"])

        // Mehrere Discs, Sonderzeichen, mehrere Genres
        let special = tracks.filter { $0.albumName == "Größe & Maße +1" }
        #expect(Set(special.map(\.discNumber)) == [1, 2])
        #expect(special.allSatisfy { $0.genres == ["Hip-Hop", "Rap"] })
        #expect(special.allSatisfy { $0.artistSortName == "unicode arger" })

        // ReplayGain aus den FLAC-Tags
        let first = tracks.filter { $0.albumName == "Erste Schwingung" }
        #expect(first.count == 5)
        #expect(first.allSatisfy { $0.trackGain != nil && $0.albumGain != nil })
        #expect(first.allSatisfy { $0.bitDepth == 24 && $0.samplingRate == 44100 })  // ffmpeg schreibt FLAC mit 24 Bit

        // Sampler
        let sampler = try #require(albums.first { $0.name == "Testbild Hits" })
        #expect(sampler.isCompilation)
        let samplerTracks = tracks.filter { $0.albumID == sampler.id }
        #expect(samplerTracks.allSatisfy { $0.isCompilation })
        #expect(Set(samplerTracks.map(\.artistName)).count > 1, "Sampler hat verschiedene Titelinterpreten")
        #expect(Set(samplerTracks.map(\.albumArtistName)).count == 1)

        // Summen
        let state = try #require(try harness.fetch(FetchDescriptor<LibraryState>()).first)
        #expect(state.trackCount == 30)
        #expect(state.albumCount == 7)
        #expect(state.totalDuration == tracks.reduce(0) { $0 + $1.duration })
        #expect(state.totalSize == tracks.reduce(0) { $0 + $1.size })
        #expect(state.lastScan != nil)
        #expect(state.serverVersion?.isEmpty == false)

        // Genres
        let genres: [LibraryGenre] = try harness.fetch()
        #expect(genres.map(\.name).contains("Hip-Hop"))
        #expect(genres.map(\.name).contains("Rap"))
        #expect(genres.reduce(0) { $0 + $1.songCount } >= 30)
    }

    @Test("Zweiter Abgleich überspringt die Mediathek, vollständiger Abgleich ändert nichts")
    func resync() async throws {
        let harness = try LiveHarness()
        try await harness.library.synchronize(using: harness.client)

        harness.transport.reset()
        let quick = try await harness.library.synchronize(using: harness.client)
        #expect(!quick.didSyncLibrary)
        #expect(!quick.hasChanges)
        #expect(harness.transport.count(of: "search3") == 0)
        #expect(harness.transport.count(of: "getAlbumList2") == 0)

        let full = try await harness.library.synchronize(using: harness.client, mode: .full)
        #expect(full.didSyncLibrary)
        #expect(full.tracks == .init(), "Dieselben Daten dürfen keine Schreibzugriffe auslösen")
        #expect(full.albums == .init())
        #expect(full.artists == .init())
    }

    @Test("Wiedergabelisten: anlegen, ändern, löschen kommt ohne Scan an")
    func playlists() async throws {
        let harness = try LiveHarness()
        try await harness.library.synchronize(using: harness.client)
        let tracks: [LibraryTrack] = try harness.fetch(FetchDescriptor(sortBy: [SortDescriptor(\.id)]))
        let ids = Array(tracks.prefix(4).map(\.id))

        let name = "LibraryStore-Test \(UUID().uuidString.prefix(8))"
        let created = try await harness.client.createPlaylist(name: name, songIDs: [ids[2], ids[0], ids[1]])
        do {
            var summary = try await harness.library.synchronize(using: harness.client)
            #expect(!summary.didSyncLibrary)
            #expect(summary.playlists.added == 1)
            var mirrored = try #require(try harness.fetch(FetchDescriptor<LibraryPlaylist>()).first { $0.id == created.playlist.id })
            #expect(mirrored.name == name)
            #expect(mirrored.trackIDs == [ids[2], ids[0], ids[1]])
            #expect(!mirrored.isReadOnly)

            try await harness.client.replacePlaylistSongs(id: created.playlist.id, songIDs: [ids[3], ids[2]])
            summary = try await harness.library.synchronize(using: harness.client)
            #expect(summary.playlists.updated == 1)
            mirrored = try #require(try harness.fetch(FetchDescriptor<LibraryPlaylist>()).first { $0.id == created.playlist.id })
            #expect(mirrored.trackIDs == [ids[3], ids[2]])
        } catch {
            try? await harness.client.deletePlaylist(id: created.playlist.id)
            throw error
        }

        try await harness.client.deletePlaylist(id: created.playlist.id)
        let summary = try await harness.library.synchronize(using: harness.client)
        #expect(summary.playlists.removed == 1)
        #expect(try !harness.fetch(FetchDescriptor<LibraryPlaylist>()).contains { $0.id == created.playlist.id })
    }

    @Test("Favoriten kommen ohne Scan an und verschwinden wieder")
    func favorites() async throws {
        let harness = try LiveHarness()
        try await harness.library.synchronize(using: harness.client)
        let tracks: [LibraryTrack] = try harness.fetch()
        let target = try #require(tracks.first { $0.albumName == "Ohne Pause" && !$0.isStarred })
        let id = target.id

        try await harness.client.star(songIDs: [id])
        do {
            let summary = try await harness.library.synchronize(using: harness.client)
            #expect(!summary.didSyncLibrary)
            #expect(summary.favoritesChanged == 1)
            let starred = try harness.fetch(FetchDescriptor<LibraryTrack>(predicate: #Predicate { $0.id == id })).first
            #expect(starred?.isStarred == true)
        } catch {
            try? await harness.client.unstar(songIDs: [id])
            throw error
        }

        try await harness.client.unstar(songIDs: [id])
        let summary = try await harness.library.synchronize(using: harness.client)
        #expect(summary.favoritesChanged == 1)
        let restored = try harness.fetch(FetchDescriptor<LibraryTrack>(predicate: #Predicate { $0.id == id })).first
        #expect(restored?.isStarred == false)
    }

    @Test("Bewertung und Favorit über die Mediathek kommen beim Server an")
    func ratingAndFavorite() async throws {
        let harness = try LiveHarness()
        try await harness.library.synchronize(using: harness.client)
        let rows = try await harness.library.trackRows()
        let target = try #require(rows.first { $0.album == "Ohne Pause" && $0.rating == 0 && !$0.isStarred })
        let id = target.id

        do {
            try await harness.library.setRating(4, trackIDs: [id], using: harness.client)
            try await harness.library.setStarred(true, trackIDs: [id], using: harness.client)
            let song = try await harness.client.song(id: id)
            #expect(song.userRating == 4)
            #expect(song.starred != nil)
            // Der Spiegel stimmt schon: Der nächste Abgleich findet nichts zu ändern.
            let summary = try await harness.library.synchronize(using: harness.client)
            #expect(summary.favoritesChanged == 0)
            let row = try await harness.library.trackRows().first { $0.id == id }
            #expect(row?.rating == 4)
            #expect(row?.isStarred == true)
        } catch {
            try? await harness.client.setRating(id: id, rating: 0)
            try? await harness.client.unstar(songIDs: [id])
            throw error
        }

        try await harness.library.setRating(0, trackIDs: [id], using: harness.client)
        try await harness.library.setStarred(false, trackIDs: [id], using: harness.client)
        let song = try await harness.client.song(id: id)
        #expect((song.userRating ?? 0) == 0)
        #expect(song.starred == nil)
    }

    @Test("Cover: echte Bilder in jeder Größe, zweiter Zugriff ohne Netzwerk")
    func covers() async throws {
        let harness = try LiveHarness()
        try await harness.library.synchronize(using: harness.client)
        let albums: [LibraryAlbum] = try harness.fetch()
        let cache = CoverArtCache(client: harness.client, location: harness.location)

        for album in albums {
            let id = try #require(album.coverArt, "\(album.name) ohne Cover")
            let image = try await cache.image(id: id, size: .grid)
            #expect(image.width > 0 && image.width <= 400, "\(album.name): \(image.width) px")
            #expect(image.width == image.height)
        }
        #expect(harness.transport.count(of: "getCoverArt") == 7)

        let id = try #require(albums.first?.coverArt)
        let thumbnail = try await cache.image(id: id, size: .thumbnail)
        #expect(thumbnail.width <= 96)
        let original = try await cache.image(id: id, size: .original)
        #expect(original.width >= thumbnail.width)

        // Nach „Neustart“: alles von der Platte.
        harness.transport.reset()
        let restarted = CoverArtCache(client: harness.client, location: harness.location)
        for album in albums {
            _ = try await restarted.image(id: try #require(album.coverArt), size: .grid)
        }
        #expect(harness.transport.count(of: "getCoverArt") == 0)
        #expect(await restarted.diskUsage() > 0)
    }
}
