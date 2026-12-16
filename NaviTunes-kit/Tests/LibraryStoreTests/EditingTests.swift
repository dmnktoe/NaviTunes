import Foundation
import NavidromeKit
import Testing
@testable import LibraryStore

@Suite("Own edits and queued scrobbles")
struct EditingTests {
    // MARK: - Ratings and favorites during a sync

    @Test("A rating made during a sync is not overwritten by the older state")
    func ratingDuringSync() async throws {
        let harness = try Harness()
        try await harness.sync()
        let library = harness.library
        harness.server.rescan()
        // The tracks are already on their way (with rating 0) when the app rates one itself.
        harness.server.whileAnswering("search3") {
            try? await library.setRating(4, trackIDs: ["t1"], using: nil)
        }
        try await harness.sync()
        #expect(try harness.track("t1")?.rating == 4)
    }

    @Test("A favorite set during a sync stays, a removed mark stays removed")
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

    @Test("Older own edits no longer apply once the server has decided otherwise")
    func oldEditsAreForgotten() async throws {
        let harness = try Harness()
        try await harness.sync()
        try await harness.library.setRating(2, trackIDs: ["t1"], using: harness.client)
        try await harness.sync()
        // Another device rates the track again.
        harness.server.rescan { $0.tracks[0].rating = 5 }
        try await harness.sync()
        #expect(try harness.track("t1")?.rating == 5)
    }

    // MARK: - Directory next to the mirror

    @Test("Opening removes only old mirrors, other files stay")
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

    // MARK: - Queued scrobbles

    @Test("Without a connection a play stays queued and goes out later")
    func backlogKeepsOfflinePlays() async throws {
        let harness = try Harness()
        let backlog = ScrobbleBacklog(location: harness.location)
        let first = Date(timeIntervalSince1970: 1_800_000_000)
        let second = first.addingTimeInterval(300)

        harness.server.fail("scrobble", onCall: 1)
        #expect(await backlog.submit(trackID: "t1", playedAt: first, using: harness.client) == false)
        #expect(await backlog.pending.map(\.trackID) == ["t1"])

        // A restart loses nothing.
        let reopened = ScrobbleBacklog(location: harness.location)
        #expect(await reopened.pending == [ScrobbleBacklog.Entry(trackID: "t1", playedAt: first)])

        harness.server.resetLog()
        #expect(await reopened.submit(trackID: "t2", playedAt: second, using: harness.client))
        #expect(harness.server.count(of: "scrobble") == 2)
        #expect(await reopened.pending.isEmpty)
        #expect(await ScrobbleBacklog(location: harness.location).pending.isEmpty)
    }

    @Test("More than the limit: the oldest are dropped")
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

    // MARK: - Playlists against the fresh state

    @Test("Reordering keeps what another device changed in the meantime")
    func reorderAgainstFreshState() async throws {
        let harness = try Harness()
        try await harness.sync()
        // The app knows ["t3", "t1", "t9"]; another device appends t5 and removes t1.
        harness.server.update { $0.playlists[0].trackIDs = ["t3", "t9", "t5"] }
        let result = try await harness.library.setPlaylistTracks(
            id: "p1", trackIDs: ["t9", "t1", "t3"], basedOn: ["t3", "t1", "t9"], using: harness.client
        )
        #expect(result == ["t9", "t3", "t5"])
        #expect(try harness.playlists().first { $0.id == "p1" }?.trackIDs == ["t9", "t3", "t5"])
        #expect(try await harness.client.playlist(id: "p1").songs.map(\.id) == ["t9", "t3", "t5"])
    }

    @Test("If the change is already on the server, nothing is replaced")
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

    @Test("Carrying a change over to a newer state")
    func rebasing() {
        // Nothing changed: the desired order applies.
        #expect(PlaylistOrder.rebasing(["b", "a"], from: ["a", "b"], onto: ["a", "b"]) == ["b", "a"])
        // Added elsewhere: goes to the end.
        #expect(PlaylistOrder.rebasing(["b", "a"], from: ["a", "b"], onto: ["a", "b", "c"]) == ["b", "a", "c"])
        // Removed elsewhere: stays gone.
        #expect(PlaylistOrder.rebasing(["b", "a"], from: ["a", "b"], onto: ["b"]) == ["b"])
        // Removed here, unchanged elsewhere: stays removed.
        #expect(PlaylistOrder.rebasing(["a"], from: ["a", "b"], onto: ["a", "b", "c"]) == ["a", "c"])
        // Duplicates count per occurrence: a second "a" was appended elsewhere.
        #expect(PlaylistOrder.rebasing(["b", "a"], from: ["a", "b"], onto: ["a", "b", "a"]) == ["b", "a", "a"])
        // One of two "a" removed elsewhere.
        #expect(PlaylistOrder.rebasing(["a", "b", "a"], from: ["a", "a", "b"], onto: ["a", "b"]) == ["a", "b"])
    }
}
