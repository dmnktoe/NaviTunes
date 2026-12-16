import Foundation
import NavidromeKit
import Testing
@testable import LibraryStore

@Suite("Wiedergabelisten bearbeiten")
struct PlaylistTests {
    private func playlist(_ id: String, in harness: Harness) throws -> LibraryPlaylist? {
        try harness.playlists().first { $0.id == id }
    }

    @Test("Anlegen: leer und mit Titeln")
    func create() async throws {
        let harness = try Harness()
        try await harness.sync()

        let empty = try await harness.library.createPlaylist(name: "Neue Liste", using: harness.client)
        let filled = try await harness.library.createPlaylist(name: "Mit Inhalt", trackIDs: ["t4", "t2", "t4"], using: harness.client)

        #expect(try harness.playlists().count == 3)
        let first = try #require(try playlist(empty, in: harness))
        #expect(first.name == "Neue Liste")
        #expect(first.trackIDs.isEmpty)
        #expect(first.songCount == 0)
        let second = try #require(try playlist(filled, in: harness))
        #expect(second.trackIDs == ["t4", "t2", "t4"], "Derselbe Titel darf mehrfach vorkommen")
        #expect(second.duration == 130 + 110 + 130)
        #expect(second.sortName == SortKey.make("Mit Inhalt"))
        // Der Server kennt dieselben Listen.
        #expect(try await harness.client.playlists().map(\.name).sorted() == ["Favorites", "Mit Inhalt", "Neue Liste"])
    }

    @Test("Umbenennen ändert Namen und Sortierschlüssel")
    func rename() async throws {
        let harness = try Harness()
        try await harness.sync()
        try await harness.library.renamePlaylist(id: "p1", to: "Élan", using: harness.client)
        let row = try #require(try playlist("p1", in: harness))
        #expect(row.name == "Élan")
        #expect(row.sortName == SortKey.make("Élan"))
        #expect(row.trackIDs == ["t3", "t1", "t9"])
        #expect(try await harness.client.playlist(id: "p1").playlist.name == "Élan")
    }

    @Test("Hinzufügen hängt an, Entfernen zählt Stellen")
    func addAndRemove() async throws {
        let harness = try Harness()
        try await harness.sync()

        try await harness.library.addToPlaylist(id: "p1", trackIDs: ["t5", "t3"], using: harness.client)
        #expect(try playlist("p1", in: harness)?.trackIDs == ["t3", "t1", "t9", "t5", "t3"])
        #expect(try playlist("p1", in: harness)?.songCount == 5)

        // Die erste „t3“ und „t9“ gehen, die zweite „t3“ bleibt.
        try await harness.library.removeFromPlaylist(id: "p1", indexes: [2, 0], using: harness.client)
        #expect(try playlist("p1", in: harness)?.trackIDs == ["t1", "t5", "t3"])
        #expect(try playlist("p1", in: harness)?.duration == 100 + 140 + 120)

        harness.server.resetLog()
        try await harness.library.addToPlaylist(id: "p1", trackIDs: [], using: harness.client)
        try await harness.library.removeFromPlaylist(id: "p1", indexes: [], using: harness.client)
        #expect(harness.server.requests.isEmpty, "Ohne Änderung keine Anfrage")
    }

    @Test("Umsortieren ersetzt die Reihenfolge")
    func reorder() async throws {
        let harness = try Harness()
        try await harness.sync()
        try await harness.library.setPlaylistTracks(id: "p1", trackIDs: ["t9", "t3", "t1"], using: harness.client)
        #expect(try playlist("p1", in: harness)?.trackIDs == ["t9", "t3", "t1"])
        #expect(try await harness.client.playlist(id: "p1").songs.map(\.id) == ["t9", "t3", "t1"])

        try await harness.library.setPlaylistTracks(id: "p1", trackIDs: [], using: harness.client)
        #expect(try playlist("p1", in: harness)?.trackIDs == [])
    }

    @Test("Reihenfolge: ziehen nach oben, nach unten, mehrere, ans Ende")
    func order() {
        let ids = ["a", "b", "c", "d", "e"]
        #expect(PlaylistOrder.moving([4], before: 0, in: ids) == ["e", "a", "b", "c", "d"])
        #expect(PlaylistOrder.moving([0], before: 3, in: ids) == ["b", "c", "a", "d", "e"])
        #expect(PlaylistOrder.moving([0], before: 5, in: ids) == ["b", "c", "d", "e", "a"])
        #expect(PlaylistOrder.moving([1, 3], before: 0, in: ids) == ["b", "d", "a", "c", "e"])
        #expect(PlaylistOrder.moving([3, 1], before: 5, in: ids) == ["a", "c", "e", "b", "d"])
        #expect(PlaylistOrder.moving([0, 4], before: 2, in: ids) == ["b", "a", "e", "c", "d"])
        // Auf sich selbst oder direkt dahinter gezogen ändert nichts.
        #expect(PlaylistOrder.moving([2], before: 2, in: ids) == ids)
        #expect(PlaylistOrder.moving([2], before: 3, in: ids) == ids)
        #expect(PlaylistOrder.moving([1, 2], before: 2, in: ids) == ids)
        // Ungültiges wird übergangen.
        #expect(PlaylistOrder.moving([9, -1], before: 0, in: ids) == ids)
        #expect(PlaylistOrder.moving([4], before: 99, in: ids) == ids)
        #expect(PlaylistOrder.moving([4], before: -5, in: ids) == ["e", "a", "b", "c", "d"])
        #expect(PlaylistOrder.moving([0], before: 1, in: []) == [])
        // Derselbe Titel mehrfach: Es zählt die Stelle, nicht die ID.
        #expect(PlaylistOrder.moving([2], before: 0, in: ["x", "y", "x"]) == ["x", "x", "y"])
        #expect(PlaylistOrder.removing([0, 2, 7], from: ["x", "y", "x", "z"]) == ["y", "z"])
        #expect(PlaylistOrder.removing([], from: ids) == ids)
    }

    @Test("Löschen entfernt die Liste hier und auf dem Server")
    func delete() async throws {
        let harness = try Harness()
        try await harness.sync()
        try await harness.library.deletePlaylist(id: "p1", using: harness.client)
        #expect(try harness.playlists().isEmpty)
        #expect(try await harness.client.playlists().isEmpty)
    }

    @Test("Lehnt der Server ab, bleibt der Spiegel beim alten Stand")
    func failure() async throws {
        let harness = try Harness()
        try await harness.sync()
        harness.server.resetLog()

        harness.server.fail("updatePlaylist", onCall: 1)
        await #expect(throws: NavidromeError.self) {
            try await harness.library.addToPlaylist(id: "p1", trackIDs: ["t5"], using: harness.client)
        }
        #expect(try playlist("p1", in: harness)?.trackIDs == ["t3", "t1", "t9"])

        harness.server.fail("createPlaylist", onCall: 1)
        await #expect(throws: NavidromeError.self) {
            try await harness.library.createPlaylist(name: "Nichts", using: harness.client)
        }
        #expect(try harness.playlists().count == 1)

        harness.server.fail("deletePlaylist", onCall: 1)
        await #expect(throws: NavidromeError.self) {
            try await harness.library.deletePlaylist(id: "p1", using: harness.client)
        }
        #expect(try harness.playlists().count == 1)
    }

    @Test("Der nächste Abgleich lädt eine selbst geänderte Liste nicht erneut")
    func noReloadAfterEdit() async throws {
        let harness = try Harness()
        try await harness.sync()
        try await harness.library.addToPlaylist(id: "p1", trackIDs: ["t5"], using: harness.client)
        harness.server.resetLog()
        let summary = try await harness.sync()
        #expect(summary.playlists.isEmpty)
        #expect(harness.server.count(of: "getPlaylist") == 0)
    }

    @Test("Eine während des Abgleichs angelegte Liste überlebt ihn")
    func createDuringSync() async throws {
        let harness = try Harness()
        try await harness.sync()
        let library = harness.library
        let client = harness.client
        // Der Abgleich hat die Übersicht schon in der Hand, da entsteht eine neue Liste.
        harness.server.whileAnswering("getPlaylists") {
            _ = try? await library.createPlaylist(name: "Zwischendurch", trackIDs: ["t2"], using: client)
        }
        try await harness.sync()
        #expect(try harness.playlists().map(\.name).sorted() == ["Favorites", "Zwischendurch"])

        // Beim Abgleich danach ist sie ganz normal dabei.
        try await harness.sync()
        #expect(try harness.playlists().count == 2)
    }

    @Test("Ein während des Abgleichs geänderter Stand wird nicht von einem älteren überschrieben")
    func editDuringSync() async throws {
        let harness = try Harness()
        try await harness.sync()
        let library = harness.library
        let client = harness.client
        harness.server.update { $0.playlists[0].changed += 5 }
        // Die Einzelheiten der Liste sind schon unterwegs, da ändert die App sie selbst.
        harness.server.whileAnswering("getPlaylist") {
            try? await library.setPlaylistTracks(id: "p1", trackIDs: ["t9", "t1"], using: client)
        }
        try await harness.sync()
        #expect(try playlist("p1", in: harness)?.trackIDs == ["t9", "t1"])
    }

    @Test("Eine während des Abgleichs gelöschte Liste kommt nicht zurück")
    func deleteDuringSync() async throws {
        let harness = try Harness()
        try await harness.sync()
        let library = harness.library
        let client = harness.client
        harness.server.update { $0.playlists[0].changed += 5 }
        harness.server.whileAnswering("getPlaylists") {
            try? await library.deletePlaylist(id: "p1", using: client)
        }
        try await harness.sync()
        #expect(try harness.playlists().isEmpty)
    }
}
