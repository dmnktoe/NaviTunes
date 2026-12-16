import Foundation
import NavidromeKit
import SwiftData
import Synchronization
import Testing
@testable import LibraryStore

@Suite("Abgleich")
struct SyncTests {
    // MARK: - Erster Abgleich

    @Test("Erster Abgleich spiegelt die ganze Mediathek")
    func initialSync() async throws {
        let harness = try Harness()
        let summary = try await harness.sync()

        #expect(summary.didSyncLibrary)
        #expect(summary.artists == .init(added: 3, updated: 0, removed: 0))
        #expect(summary.albums == .init(added: 4, updated: 0, removed: 0))
        #expect(summary.tracks == .init(added: 10, updated: 0, removed: 0))
        #expect(summary.playlists == .init(added: 1, updated: 0, removed: 0))
        #expect(summary.hasChanges)

        #expect(try harness.artists().map(\.name) == ["The Alphas", "Émile Zeta", "Various Artists"])
        #expect(try harness.albums().map(\.name) == ["First", "Second", "Ça ira", "Sampler"])
        #expect(try harness.tracks().count == 10)
        #expect(try harness.genres().map(\.name) == ["Chanson", "Indie", "Pop", "Rock"])
    }

    @Test("Felder eines Titels: Sortierschlüssel, Suchtext, Albumcover")
    func trackMapping() async throws {
        let harness = try Harness()
        try await harness.sync()

        let track = try #require(try harness.track("t6"))
        #expect(track.title == "Été")
        #expect(track.sortTitle == "ete")
        #expect(track.artistName == "Émile Zeta")
        #expect(track.artistID == "a2")
        #expect(track.artistSortName == "emile zeta")
        #expect(track.albumName == "Ça ira")
        #expect(track.albumID == "al3")
        #expect(track.albumSortName == "ca ira")
        #expect(track.albumArtistName == "Émile Zeta")
        #expect(track.albumArtistID == "a2")
        #expect(track.trackNumber == 1)
        #expect(track.discNumber == 1)
        #expect(track.year == 2010)
        #expect(track.genre == "Chanson")
        #expect(track.duration == 150)
        #expect(track.size == 1500)
        #expect(track.suffix == "flac")
        #expect(track.samplingRate == 44100)
        #expect(track.coverArt == "al-al3_0001", "Titel benutzen das Cover ihres Albums")
        #expect(track.searchText == "ete emile zeta ca ira chanson")
        #expect(track.comment == nil)
        #expect(track.bpm == 0)
        #expect(track.trackGain == nil)
        #expect(!track.isCompilation)
        #expect(!track.isStarred)

        #expect(try harness.track("t3")?.rating == 5)
    }

    @Test("Artikel werden beim Sortieren übergangen")
    func ignoredArticles() async throws {
        let harness = try Harness()
        try await harness.sync()

        #expect(try harness.artists().first { $0.id == "a1" }?.sortName == "alphas")
        #expect(try harness.album("al1")?.artistSortName == "alphas")
        #expect(try harness.track("t1")?.artistSortName == "alphas")
        #expect(try harness.state()?.ignoredArticles == "The El La")
    }

    @Test("Sampler: Titelinterpret und Albuminterpret getrennt")
    func compilation() async throws {
        let harness = try Harness()
        try await harness.sync()

        let track = try #require(try harness.track("t10"))
        #expect(track.isCompilation)
        #expect(track.artistName == "Nobody")
        #expect(track.artistID == nil)
        #expect(track.artistSortName == "nobody")
        #expect(track.albumArtistName == "Various Artists")
        #expect(track.albumArtistID == "a3")
        #expect(track.albumArtistSortName == "various artists")
        #expect(try harness.album("al4")?.isCompilation == true)
    }

    @Test("Mehrere Genres bleiben einzeln filterbar")
    func genreFilter() async throws {
        let harness = try Harness()
        try await harness.sync()

        #expect(try harness.album("al2")?.genres == ["Rock", "Indie"])
        #expect(try harness.track("t4")?.genres == ["Rock", "Indie"])

        let context = ModelContext(harness.library.container)
        let indie = LibraryTrack.genreFilter("Indie")
        let rock = LibraryTrack.genreFilter("Rock")
        let ro = LibraryTrack.genreFilter("Ro")
        #expect(try context.fetchCount(FetchDescriptor<LibraryTrack>(predicate: #Predicate { $0.genresJoined.contains(indie) })) == 2)
        #expect(try context.fetchCount(FetchDescriptor<LibraryTrack>(predicate: #Predicate { $0.genresJoined.contains(rock) })) == 5)
        #expect(try context.fetchCount(FetchDescriptor<LibraryTrack>(predicate: #Predicate { $0.genresJoined.contains(ro) })) == 0)
    }

    @Test("Wiedergabeliste behält ihre Reihenfolge")
    func playlistOrder() async throws {
        let harness = try Harness()
        try await harness.sync()

        let playlist = try #require(try harness.playlists().first)
        #expect(playlist.name == "Favorites")
        #expect(playlist.trackIDs == ["t3", "t1", "t9"])
        #expect(playlist.songCount == 3)
        #expect(playlist.duration == 120 + 100 + 180)
        #expect(playlist.owner == "admin")
    }

    @Test("Summen für die Statusleiste")
    func totals() async throws {
        let harness = try Harness()
        try await harness.sync()

        let state = try #require(try harness.state())
        #expect(state.artistCount == 3)
        #expect(state.albumCount == 4)
        #expect(state.trackCount == 10)
        #expect(state.totalDuration == (100...190).filter { $0 % 10 == 0 }.reduce(0, +))
        #expect(state.totalSize == (1000...1900).filter { $0 % 100 == 0 }.reduce(0, +))
        #expect(state.formats == [
            FormatUsage(name: "flac", trackCount: 8, size: (1000...1700).filter { $0 % 100 == 0 }.reduce(0, +)),
            FormatUsage(name: "mp3", trackCount: 2, size: 1800 + 1900),
        ])
        #expect(state.serverVersion == "0.65.0 (fake)")
        #expect(state.lastScan == Date(timeIntervalSince1970: 1_800_000_000))
        #expect(state.lastFullSync != nil)
    }

    @Test("Seitenweises Laden, auch wenn der Server Seiten kürzt", arguments: [(3, 500), (500, 4), (7, 2)])
    func paging(pageSize: Int, serverLimit: Int) async throws {
        var fake = FakeLibrary.small
        fake.maxPageSize = serverLimit
        let harness = try Harness(fake, pageSize: pageSize)
        try await harness.sync()

        #expect(try harness.tracks().count == 10)
        #expect(try harness.albums().count == 4)
        let effective = min(pageSize, serverLimit)
        #expect(harness.server.count(of: "search3") == 10 / effective + 1 + (10 % effective == 0 ? 0 : 1))
    }

    // MARK: - Folgeabgleich

    @Test("Ohne neuen Scan wird die Mediathek nicht erneut geladen")
    func skipsWhenUnchanged() async throws {
        let harness = try Harness()
        try await harness.sync()
        harness.server.resetLog()

        let summary = try await harness.sync()
        #expect(!summary.didSyncLibrary)
        #expect(!summary.hasChanges)
        #expect(harness.server.requests == ["ping", "getScanStatus", "getPlaylists", "getStarred2"])
    }

    @Test("Nach einem Scan: Neues kommt dazu, Geändertes wird aktualisiert, Gelöschtes verschwindet")
    func incrementalSync() async throws {
        let harness = try Harness()
        try await harness.sync()

        harness.server.rescan { library in
            library.tracks.removeAll { $0.id == "t2" }
            library.tracks[library.tracks.firstIndex { $0.id == "t5" }!].title = "Fünf"
            library.artists.append(FakeArtist(id: "a4", name: "Newcomer"))
            library.albums.append(FakeAlbum(id: "al5", name: "Debut", artistID: "a4", year: 2026, genres: ["Jazz"]))
            library.tracks.append(FakeTrack(id: "t11", title: "Hello", albumID: "al5"))
            library.tracks.append(FakeTrack(id: "t12", title: "World", albumID: "al5", track: 2))
        }
        let summary = try await harness.sync()

        #expect(summary.didSyncLibrary)
        #expect(summary.artists == .init(added: 1, updated: 0, removed: 0))
        // „First“ hat jetzt einen Titel weniger, „Debut“ ist neu.
        #expect(summary.albums == .init(added: 1, updated: 1, removed: 0))
        #expect(summary.tracks == .init(added: 2, updated: 1, removed: 1))

        #expect(try harness.track("t2") == nil)
        #expect(try harness.track("t5")?.title == "Fünf")
        #expect(try harness.track("t5")?.sortTitle == "funf")
        #expect(try harness.track("t11")?.albumArtistName == "Newcomer")
        #expect(try harness.album("al1")?.songCount == 2)
        #expect(try harness.genres().map(\.name) == ["Chanson", "Indie", "Jazz", "Pop", "Rock"])
        #expect(try harness.state()?.trackCount == 11)
        // Die Wiedergabeliste hat den gelöschten Titel nie enthalten und bleibt unangetastet.
        #expect(summary.playlists.isEmpty)
    }

    @Test("Ein unveränderter Scan-Durchlauf schreibt nichts")
    func rescanWithoutChanges() async throws {
        let harness = try Harness()
        try await harness.sync()

        harness.server.rescan()
        let summary = try await harness.sync()
        #expect(summary.didSyncLibrary)
        #expect(!summary.hasChanges)
    }

    @Test("Ganzes Album samt Interpret und Genre verschwindet")
    func removesAlbumAndArtist() async throws {
        let harness = try Harness()
        try await harness.sync()

        harness.server.rescan { library in
            library.tracks.removeAll { $0.albumID == "al3" }
            library.albums.removeAll { $0.id == "al3" }
            library.artists.removeAll { $0.id == "a2" }
        }
        let summary = try await harness.sync()

        #expect(summary.tracks.removed == 3)
        #expect(summary.albums.removed == 1)
        #expect(summary.artists.removed == 1)
        #expect(try harness.tracks().count == 7)
        #expect(try harness.album("al3") == nil)
        #expect(try !harness.artists().contains { $0.id == "a2" })
        #expect(try !harness.genres().contains { $0.name == "Chanson" })
    }

    @Test("Vollständiger Abgleich lädt auch ohne Scan neu (Bewertungen anderer Geräte)")
    func fullMode() async throws {
        let harness = try Harness()
        try await harness.sync()

        harness.server.update { library in
            library.tracks[0].rating = 3
            library.tracks[0].playCount = 7
        }
        #expect(try await !harness.sync().hasChanges, "Ohne Scan bleibt die Änderung unbemerkt")

        let summary = try await harness.sync(.full)
        #expect(summary.didSyncLibrary)
        #expect(summary.tracks == .init(added: 0, updated: 1, removed: 0))
        #expect(try harness.track("t1")?.rating == 3)
        #expect(try harness.track("t1")?.playCount == 7)
    }

    // MARK: - Wiedergabelisten und Favoriten ohne Scan

    @Test("Wiedergabelisten: nur geänderte werden neu geladen, gelöschte entfernt")
    func playlistChanges() async throws {
        let harness = try Harness()
        harness.server.update { $0.playlists.append(FakePlaylist(id: "p2", name: "Zweite", trackIDs: ["t4"])) }
        try await harness.sync()
        #expect(try harness.playlists().count == 2)

        harness.server.resetLog()
        harness.server.update { library in
            library.playlists[0].trackIDs = ["t9", "t3"]
            library.playlists[0].name = "Favoriten"
            library.playlists[0].changed += 10
        }
        var summary = try await harness.sync()
        #expect(!summary.didSyncLibrary)
        #expect(summary.playlists == .init(added: 0, updated: 1, removed: 0))
        #expect(harness.server.count(of: "getPlaylist") == 1, "Die unveränderte Liste wird nicht erneut geladen")
        #expect(try harness.playlists().first?.trackIDs == ["t9", "t3"])
        #expect(try harness.playlists().first?.name == "Favoriten")

        harness.server.update { library in
            library.playlists.removeAll { $0.id == "p1" }
            library.playlists.append(FakePlaylist(id: "p3", name: "Dritte", trackIDs: []))
        }
        summary = try await harness.sync()
        #expect(summary.playlists == .init(added: 1, updated: 0, removed: 1))
        #expect(try harness.playlists().map(\.id) == ["p2", "p3"])
    }

    @Test("Intelligente Wiedergabelisten werden immer neu geladen")
    func smartPlaylists() async throws {
        let harness = try Harness()
        harness.server.update { $0.playlists[0].isReadOnly = true }
        try await harness.sync()

        harness.server.resetLog()
        harness.server.update { $0.playlists[0].trackIDs = ["t1"] }  // Änderungsdatum bleibt gleich
        let summary = try await harness.sync()
        #expect(harness.server.count(of: "getPlaylist") == 1)
        #expect(summary.playlists.updated == 1)
        #expect(try harness.playlists().first?.trackIDs == ["t1"])
        #expect(try harness.playlists().first?.isReadOnly == true)
    }

    @Test("Favoriten von anderen Geräten kommen ohne Scan an und verschwinden wieder")
    func favorites() async throws {
        let harness = try Harness()
        let when = Date(timeIntervalSince1970: 1_795_000_000)
        harness.server.update { $0.tracks[0].starred = when }
        try await harness.sync()
        #expect(try harness.track("t1")?.starred == when)

        harness.server.update { library in
            library.tracks[0].starred = nil
            library.tracks[4].starred = when
            library.albums[1].starred = when
            library.artists[2].starred = when
        }
        var summary = try await harness.sync()
        #expect(!summary.didSyncLibrary)
        #expect(summary.favoritesChanged == 4)
        #expect(try harness.track("t1")?.isStarred == false)
        #expect(try harness.track("t5")?.starred == when)
        #expect(try harness.album("al2")?.starred == when)
        #expect(try harness.artists().first { $0.id == "a3" }?.starred == when)

        summary = try await harness.sync()
        #expect(summary.favoritesChanged == 0)
    }

    // MARK: - Fehler, Abbruch, Gleichzeitigkeit

    @Test("Bricht das Laden ab, bleibt der alte Stand vollständig erhalten und der nächste Versuch holt alles nach")
    func failureKeepsOldData() async throws {
        let harness = try Harness(pageSize: 4)
        try await harness.sync()
        let scanBefore = try harness.state()?.lastScan

        harness.server.rescan { library in
            library.tracks.removeAll { $0.id == "t1" }
        }
        harness.server.resetLog()
        harness.server.fail("search3", onCall: 2)

        let error = try await #require(throws: NavidromeError.self) { try await harness.sync() }
        #expect(error == .transport(.networkConnectionLost))
        #expect(try harness.track("t1") != nil, "Gelöscht wird erst nach vollständigem Laden")
        #expect(try harness.tracks().count == 10)
        #expect(try harness.state()?.lastScan == scanBefore, "Der Scan gilt weiter als nicht verarbeitet")

        let summary = try await harness.sync()
        #expect(summary.didSyncLibrary)
        #expect(summary.tracks.removed == 1)
        #expect(try harness.track("t1") == nil)
    }

    @Test("Zwei gleichzeitige Aufrufe lösen nur einen Abgleich aus")
    func concurrentCallsShareOneSync() async throws {
        let harness = try Harness()
        harness.server.setDelay(.milliseconds(20))

        async let first = harness.sync()
        async let second = harness.sync()
        let (a, b) = try await (first, second)

        #expect(a == b)
        #expect(harness.server.count(of: "getArtists") == 1)
        #expect(!harness.library.isSynchronizing)
        #expect(try harness.tracks().count == 10)
    }

    @Test("Abbruch beendet den Abgleich, der nächste läuft normal")
    func cancellation() async throws {
        let harness = try Harness(pageSize: 2)
        harness.server.setDelay(.milliseconds(50))

        let task = Task { try await harness.sync() }
        try await Task.sleep(for: .milliseconds(120))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!harness.library.isSynchronizing)
        #expect(try harness.state()?.lastFullSync == nil)

        harness.server.setDelay(nil)
        let summary = try await harness.sync()
        #expect(summary.didSyncLibrary)
        #expect(try harness.tracks().count == 10)
    }

    @Test("Fortschritt wird gemeldet")
    func progress() async throws {
        let harness = try Harness(pageSize: 4)
        let reports = Mutex<[SyncProgress]>([])
        try await harness.library.synchronize(using: harness.client) { report in
            reports.withLock { $0.append(report) }
        }

        let all = reports.withLock { $0 }
        #expect(all.first?.phase == .checking)
        #expect(all.map(\.phase).contains(.artists))
        #expect(all.map(\.phase).contains(.cleaningUp))
        let tracks = all.filter { $0.phase == .tracks }
        #expect(tracks.map(\.completed) == [4, 8, 10])
        #expect(tracks.last?.fraction == 1)
        #expect(all.last == SyncProgress(phase: .playlists, completed: 1, total: 1))
    }
}

@Suite("Ablage")
struct StorageTests {
    @Test("Der Spiegel übersteht einen Neustart")
    func persistence() async throws {
        let harness = try Harness()
        try await harness.sync()

        let reopened = try Library(location: harness.location)
        let context = ModelContext(reopened.container)
        #expect(try context.fetchCount(FetchDescriptor<LibraryTrack>()) == 10)
        #expect(try context.fetch(FetchDescriptor<LibraryState>()).first?.trackCount == 10)

        harness.server.resetLog()
        let summary = try await reopened.synchronize(using: harness.client)
        #expect(!summary.didSyncLibrary, "Der Scan-Stand ist mitgespeichert")
    }

    @Test("Daten eines Servers lassen sich vollständig löschen")
    func removeData() async throws {
        let harness = try Harness()
        try await harness.sync()
        _ = try await CoverArtCache(client: harness.client, location: harness.location).data(id: "al-1", size: .grid)
        #expect(harness.library.databaseSize() > 0)
        #expect(FileManager.default.fileExists(atPath: harness.location.coversDirectory.path))

        Library.removeData(at: harness.location)
        #expect(!FileManager.default.fileExists(atPath: harness.location.supportDirectory.path))
        #expect(!FileManager.default.fileExists(atPath: harness.location.cachesDirectory.path))

        // Danach beginnt ein neuer Spiegel leer.
        let fresh = try Library(location: harness.location)
        #expect(try ModelContext(fresh.container).fetchCount(FetchDescriptor<LibraryTrack>()) == 0)
    }

    @Test("Jeder Server und jeder Benutzer bekommt einen eigenen Spiegel")
    func separateStores() {
        let root = URL(filePath: "/tmp/x")
        let base = LibraryLocation(configuration: Harness.configuration, root: root)
        let otherUser = LibraryLocation(
            configuration: ServerConfiguration(baseURL: Harness.configuration.baseURL, username: "bert", password: "geheim"),
            root: root
        )
        let otherServer = LibraryLocation(
            configuration: ServerConfiguration(baseURL: URL(string: "https://andere.example.com")!, username: "anna", password: "geheim"),
            root: root
        )
        let otherPassword = LibraryLocation(
            configuration: ServerConfiguration(baseURL: Harness.configuration.baseURL, username: "anna", password: "neu"),
            root: root
        )
        #expect(base.storeURL != otherUser.storeURL)
        #expect(base.storeURL != otherServer.storeURL)
        #expect(base.storeURL == otherPassword.storeURL, "Ein neues Passwort ändert die Mediathek nicht")
        #expect(base.serverID.count == 16)
        #expect(base.storeURL.path().hasSuffix("/v\(LibraryLocation.schemaVersion)/library.store"))
        #expect(!base.storeURL.path().contains("anna"))
    }

    @Test("Spiegel einer älteren Schema-Version werden weggeräumt")
    func removesOldSchemaVersions() async throws {
        let harness = try Harness()
        let old = harness.location.supportDirectory.appending(path: "v0")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        try Data("alt".utf8).write(to: old.appending(path: "library.store"))

        _ = try Library(location: harness.location)
        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(FileManager.default.fileExists(atPath: harness.location.storeURL.path))
    }

    @Test("Eine beschädigte Datenbank wird verworfen und neu angelegt")
    func recoversFromCorruptStore() async throws {
        let root = URL.temporaryDirectory.appending(path: "NaviTunesTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let location = LibraryLocation(configuration: Harness.configuration, root: root)
        try FileManager.default.createDirectory(at: location.storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 0x42, count: 4096).write(to: location.storeURL)

        let library = try Library(location: location)
        #expect(try ModelContext(library.container).fetchCount(FetchDescriptor<LibraryTrack>()) == 0)
    }
}

@Suite("Sortierschlüssel")
struct SortKeyTests {
    @Test(arguments: [
        ("The Beatles", "beatles"),
        ("the the", "the"),
        ("The", "the"),
        ("Theater", "theater"),
        ("Ünïcödé Ärger", "unicode arger"),
        ("  La Düsseldorf ", "dusseldorf"),
        ("El Último", "ultimo"),
        ("ＡＢＣ", "abc"),
        ("", ""),
    ])
    func make(name: String, expected: String) {
        #expect(SortKey.make(name, ignoring: ["The", "El", "La"]) == expected)
    }

    @Test("Suchtext: gefaltet, ohne Doppelte und Leeres")
    func searchText() {
        #expect(SortKey.searchText(["Été", "Émile", nil, "", "émile", "Ça ira"]) == "ete emile ca ira")
        #expect(SortKey.fold("  ÉTÉ ") == "ete")
    }
}
