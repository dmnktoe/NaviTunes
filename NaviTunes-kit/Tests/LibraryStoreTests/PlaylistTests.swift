import Foundation
import NavidromeKit
import Testing
@testable import LibraryStore

@Suite("Editing playlists")
struct PlaylistTests {
    private func playlist(_ id: String, in harness: Harness) throws -> LibraryPlaylist? {
        try harness.playlists().first { $0.id == id }
    }

    @Test("Create: empty and with tracks")
    func create() async throws {
        let harness = try Harness()
        try await harness.sync()

        let empty = try await harness.library.createPlaylist(name: "New Playlist", using: harness.client)
        let filled = try await harness.library.createPlaylist(name: "With Tracks", trackIDs: ["t4", "t2", "t4"], using: harness.client)

        #expect(try harness.playlists().count == 3)
        let first = try #require(try playlist(empty, in: harness))
        #expect(first.name == "New Playlist")
        #expect(first.trackIDs.isEmpty)
        #expect(first.songCount == 0)
        let second = try #require(try playlist(filled, in: harness))
        #expect(second.trackIDs == ["t4", "t2", "t4"], "The same track may appear more than once")
        #expect(second.duration == 130 + 110 + 130)
        #expect(second.sortName == SortKey.make("With Tracks"))
        // The server knows the same playlists.
        #expect(try await harness.client.playlists().map(\.name).sorted() == ["Favorites", "New Playlist", "With Tracks"])
    }

    @Test("Renaming changes name and sort key")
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

    @Test("Adding appends, removing counts positions")
    func addAndRemove() async throws {
        let harness = try Harness()
        try await harness.sync()

        try await harness.library.addToPlaylist(id: "p1", trackIDs: ["t5", "t3"], using: harness.client)
        #expect(try playlist("p1", in: harness)?.trackIDs == ["t3", "t1", "t9", "t5", "t3"])
        #expect(try playlist("p1", in: harness)?.songCount == 5)

        // The first "t3" and "t9" go, the second "t3" stays.
        try await harness.library.removeFromPlaylist(id: "p1", indexes: [2, 0], using: harness.client)
        #expect(try playlist("p1", in: harness)?.trackIDs == ["t1", "t5", "t3"])
        #expect(try playlist("p1", in: harness)?.duration == 100 + 140 + 120)

        harness.server.resetLog()
        try await harness.library.addToPlaylist(id: "p1", trackIDs: [], using: harness.client)
        try await harness.library.removeFromPlaylist(id: "p1", indexes: [], using: harness.client)
        #expect(harness.server.requests.isEmpty, "No change, no request")
    }

    @Test("Reordering replaces the order")
    func reorder() async throws {
        let harness = try Harness()
        try await harness.sync()
        try await harness.library.setPlaylistTracks(id: "p1", trackIDs: ["t9", "t3", "t1"], using: harness.client)
        #expect(try playlist("p1", in: harness)?.trackIDs == ["t9", "t3", "t1"])
        #expect(try await harness.client.playlist(id: "p1").songs.map(\.id) == ["t9", "t3", "t1"])

        try await harness.library.setPlaylistTracks(id: "p1", trackIDs: [], using: harness.client)
        #expect(try playlist("p1", in: harness)?.trackIDs == [])
    }

    @Test("Order: move up, down, several, to the end")
    func order() {
        let ids = ["a", "b", "c", "d", "e"]
        #expect(PlaylistOrder.moving([4], before: 0, in: ids) == ["e", "a", "b", "c", "d"])
        #expect(PlaylistOrder.moving([0], before: 3, in: ids) == ["b", "c", "a", "d", "e"])
        #expect(PlaylistOrder.moving([0], before: 5, in: ids) == ["b", "c", "d", "e", "a"])
        #expect(PlaylistOrder.moving([1, 3], before: 0, in: ids) == ["b", "d", "a", "c", "e"])
        #expect(PlaylistOrder.moving([3, 1], before: 5, in: ids) == ["a", "c", "e", "b", "d"])
        #expect(PlaylistOrder.moving([0, 4], before: 2, in: ids) == ["b", "a", "e", "c", "d"])
        // Dragging onto itself or directly after itself changes nothing.
        #expect(PlaylistOrder.moving([2], before: 2, in: ids) == ids)
        #expect(PlaylistOrder.moving([2], before: 3, in: ids) == ids)
        #expect(PlaylistOrder.moving([1, 2], before: 2, in: ids) == ids)
        // Invalid positions are skipped.
        #expect(PlaylistOrder.moving([9, -1], before: 0, in: ids) == ids)
        #expect(PlaylistOrder.moving([4], before: 99, in: ids) == ids)
        #expect(PlaylistOrder.moving([4], before: -5, in: ids) == ["e", "a", "b", "c", "d"])
        #expect(PlaylistOrder.moving([0], before: 1, in: []) == [])
        // The same track more than once: the position counts, not the ID.
        #expect(PlaylistOrder.moving([2], before: 0, in: ["x", "y", "x"]) == ["x", "x", "y"])
        #expect(PlaylistOrder.removing([0, 2, 7], from: ["x", "y", "x", "z"]) == ["y", "z"])
        #expect(PlaylistOrder.removing([], from: ids) == ids)
    }

    @Test("Deleting removes the playlist here and on the server")
    func delete() async throws {
        let harness = try Harness()
        try await harness.sync()
        try await harness.library.deletePlaylist(id: "p1", using: harness.client)
        #expect(try harness.playlists().isEmpty)
        #expect(try await harness.client.playlists().isEmpty)
    }

    @Test("If the server refuses, the mirror keeps its previous state")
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
            try await harness.library.createPlaylist(name: "Nothing", using: harness.client)
        }
        #expect(try harness.playlists().count == 1)

        harness.server.fail("deletePlaylist", onCall: 1)
        await #expect(throws: NavidromeError.self) {
            try await harness.library.deletePlaylist(id: "p1", using: harness.client)
        }
        #expect(try harness.playlists().count == 1)
    }

    @Test("The next sync does not reload a playlist the app changed itself")
    func noReloadAfterEdit() async throws {
        let harness = try Harness()
        try await harness.sync()
        try await harness.library.addToPlaylist(id: "p1", trackIDs: ["t5"], using: harness.client)
        harness.server.resetLog()
        let summary = try await harness.sync()
        #expect(summary.playlists.isEmpty)
        #expect(harness.server.count(of: "getPlaylist") == 0)
    }

    @Test("A playlist created during a sync survives it")
    func createDuringSync() async throws {
        let harness = try Harness()
        try await harness.sync()
        let library = harness.library
        let client = harness.client
        // The sync already has the overview in hand when a new playlist is created.
        harness.server.whileAnswering("getPlaylists") {
            _ = try? await library.createPlaylist(name: "Meanwhile", trackIDs: ["t2"], using: client)
        }
        try await harness.sync()
        #expect(try harness.playlists().map(\.name).sorted() == ["Favorites", "Meanwhile"])

        // In the sync after that it is included as usual.
        try await harness.sync()
        #expect(try harness.playlists().count == 2)
    }

    @Test("A state changed during a sync is not overwritten by an older one")
    func editDuringSync() async throws {
        let harness = try Harness()
        try await harness.sync()
        let library = harness.library
        let client = harness.client
        harness.server.update { $0.playlists[0].changed += 5 }
        // The playlist's details are already on their way when the app changes it itself.
        harness.server.whileAnswering("getPlaylist") {
            try? await library.setPlaylistTracks(id: "p1", trackIDs: ["t9", "t1"], using: client)
        }
        try await harness.sync()
        #expect(try playlist("p1", in: harness)?.trackIDs == ["t9", "t1"])
    }

    @Test("A playlist deleted during a sync does not come back")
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
