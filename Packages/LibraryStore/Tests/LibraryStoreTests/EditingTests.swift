import Foundation
import NavidromeKit
import Testing
@testable import LibraryStore

@Suite("Eigene Änderungen und aufgestaute Meldungen")
struct EditingTests {
    // MARK: - Bewertungen und Favoriten während eines Abgleichs

    @Test("Eine Bewertung während eines Abgleichs wird nicht vom älteren Stand überschrieben")
    func ratingDuringSync() async throws {
        let harness = try Harness()
        try await harness.sync()
        let library = harness.library
        harness.server.rescan()
        // Die Titel sind schon unterwegs (mit Bewertung 0), da bewertet die App selbst.
        harness.server.whileAnswering("search3") {
            try? await library.setRating(4, trackIDs: ["t1"], using: nil)
        }
        try await harness.sync()
        #expect(try harness.track("t1")?.rating == 4)
    }

    @Test("Ein Favorit während eines Abgleichs bleibt, eine entfernte Markierung bleibt entfernt")
    func starDuringSync() async throws {
        let harness = try Harness()
        let when = Date(timeIntervalSince1970: 1_795_000_000)
        harness.server.update { $0.tracks[1].starred = when }
        try await harness.sync()
        let library = harness.library
        harness.server.whileAnswering("getStarred2") {
            try? await library.setStarred(true, trackIDs: ["t1"], using: nil)
            try? await library.setStarred(false, trackIDs: ["t2"], using: nil)
        }
        try await harness.sync()
        #expect(try harness.track("t1")?.isStarred == true)
        #expect(try harness.track("t2")?.isStarred == false)
    }

    @Test("Ältere eigene Änderungen gelten nicht mehr, wenn der Server inzwischen anders entschieden hat")
    func oldEditsAreForgotten() async throws {
        let harness = try Harness()
        try await harness.sync()
        try await harness.library.setRating(2, trackIDs: ["t1"], using: harness.client)
        try await harness.sync()
        // Ein anderes Gerät bewertet neu.
        harness.server.rescan { $0.tracks[0].rating = 5 }
        try await harness.sync()
        #expect(try harness.track("t1")?.rating == 5)
    }

    // MARK: - Ordner neben dem Spiegel

    @Test("Beim Öffnen verschwinden nur alte Spiegel, andere Dateien bleiben")
    func keepsForeignFiles() async throws {
        let harness = try Harness()
        let support = harness.location.supportDirectory
        let downloads = support.appending(path: "Downloads")
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: support.appending(path: "scrobbles.json"))
        let old = support.appending(path: "v1")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)

        _ = try Library(location: harness.location)
        #expect(FileManager.default.fileExists(atPath: downloads.path))
        #expect(FileManager.default.fileExists(atPath: support.appending(path: "scrobbles.json").path))
        #expect(!FileManager.default.fileExists(atPath: old.path))
    }

    @Test(arguments: [("v1", true), ("v12", true), ("v", false), ("vx", false), ("Downloads", false), ("v1.bak", false)])
    func mirrorDirectoryNames(name: String, expected: Bool) {
        #expect(LibraryLocation.isMirrorDirectory(name) == expected)
    }

    // MARK: - Aufgestaute Meldungen

    @Test("Ohne Verbindung bleibt eine Wiedergabe liegen und geht später mit hinaus")
    func backlogKeepsOfflinePlays() async throws {
        let harness = try Harness()
        let backlog = ScrobbleBacklog(location: harness.location)
        let first = Date(timeIntervalSince1970: 1_800_000_000)
        let second = first.addingTimeInterval(300)

        harness.server.fail("scrobble", onCall: 1)
        #expect(await backlog.submit(trackID: "t1", playedAt: first, using: harness.client) == false)
        #expect(await backlog.pending.map(\.trackID) == ["t1"])

        // Ein Neustart verliert nichts.
        let reopened = ScrobbleBacklog(location: harness.location)
        #expect(await reopened.pending == [ScrobbleBacklog.Entry(trackID: "t1", playedAt: first)])

        harness.server.resetLog()
        #expect(await reopened.submit(trackID: "t2", playedAt: second, using: harness.client))
        #expect(harness.server.count(of: "scrobble") == 2)
        #expect(await reopened.pending.isEmpty)
        #expect(await ScrobbleBacklog(location: harness.location).pending.isEmpty)
    }

    @Test("Mehr als die Obergrenze: die ältesten fallen weg")
    func backlogCapacity() async throws {
        let root = URL.temporaryDirectory.appending(path: "NaviTunesTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appending(path: "scrobbles.json")
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let entries = (0..<(ScrobbleBacklog.capacity + 3)).map {
            ScrobbleBacklog.Entry(trackID: "t\($0)", playedAt: start.addingTimeInterval(Double($0)))
        }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(Array(entries.dropLast())).write(to: file)

        let backlog = ScrobbleBacklog(fileURL: file)
        let harness = try Harness()
        harness.server.fail("scrobble", onCall: 1)
        let last = try #require(entries.last)
        await backlog.submit(trackID: last.trackID, playedAt: last.playedAt, using: harness.client)
        let pending = await backlog.pending
        #expect(pending.count == ScrobbleBacklog.capacity)
        #expect(pending.first?.trackID == "t3")
        #expect(pending.last?.trackID == last.trackID)
    }

    // MARK: - Wiedergabelisten gegen den frischen Stand

    @Test("Umsortieren übernimmt, was ein anderes Gerät inzwischen geändert hat")
    func reorderAgainstFreshState() async throws {
        let harness = try Harness()
        try await harness.sync()
        // Die App kennt ["t3", "t1", "t9"]; ein anderes Gerät hängt t5 an und entfernt t1.
        harness.server.update { $0.playlists[0].trackIDs = ["t3", "t9", "t5"] }
        let result = try await harness.library.setPlaylistTracks(
            id: "p1", trackIDs: ["t9", "t1", "t3"], basedOn: ["t3", "t1", "t9"], using: harness.client
        )
        #expect(result == ["t9", "t3", "t5"])
        #expect(try harness.playlists().first { $0.id == "p1" }?.trackIDs == ["t9", "t3", "t5"])
        #expect(try await harness.client.playlist(id: "p1").songs.map(\.id) == ["t9", "t3", "t5"])
    }

    @Test("Ist die Änderung schon auf dem Server, wird nichts ersetzt")
    func reorderAlreadyApplied() async throws {
        let harness = try Harness()
        try await harness.sync()
        harness.server.update { $0.playlists[0].trackIDs = ["t1", "t3", "t9"] }
        harness.server.resetLog()
        let result = try await harness.library.setPlaylistTracks(
            id: "p1", trackIDs: ["t1", "t3", "t9"], basedOn: ["t3", "t1", "t9"], using: harness.client
        )
        #expect(result == ["t1", "t3", "t9"])
        #expect(harness.server.count(of: "updatePlaylist") == 0)
    }

    @Test("Übertragen einer Änderung auf einen neueren Stand")
    func rebasing() {
        // Nichts geändert: das Gewünschte gilt.
        #expect(PlaylistOrder.rebasing(["b", "a"], from: ["a", "b"], onto: ["a", "b"]) == ["b", "a"])
        // Anderswo hinzugefügt: kommt ans Ende.
        #expect(PlaylistOrder.rebasing(["b", "a"], from: ["a", "b"], onto: ["a", "b", "c"]) == ["b", "a", "c"])
        // Anderswo entfernt: bleibt weg.
        #expect(PlaylistOrder.rebasing(["b", "a"], from: ["a", "b"], onto: ["b"]) == ["b"])
        // Hier entfernt, anderswo unverändert: bleibt entfernt.
        #expect(PlaylistOrder.rebasing(["a"], from: ["a", "b"], onto: ["a", "b", "c"]) == ["a", "c"])
        // Doppelte zählen je Vorkommen: anderswo wurde ein zweites „a“ angehängt.
        #expect(PlaylistOrder.rebasing(["b", "a"], from: ["a", "b"], onto: ["a", "b", "a"]) == ["b", "a", "a"])
        // Anderswo eines von zwei „a“ entfernt.
        #expect(PlaylistOrder.rebasing(["a", "b", "a"], from: ["a", "a", "b"], onto: ["a", "b"]) == ["a", "b"])
    }
}
