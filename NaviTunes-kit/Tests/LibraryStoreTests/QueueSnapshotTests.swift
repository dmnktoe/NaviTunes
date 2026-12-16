import Foundation
import Testing
@testable import LibraryStore

@Suite("Saved play queue")
struct QueueSnapshotTests {
    private let savedAt = Date(timeIntervalSince1970: 1_800_000_000)

    private func snapshot(
        _ trackIDs: [String], source: [String]? = nil, current: Int?, position: TimeInterval = 42
    ) -> QueueSnapshot {
        QueueSnapshot(
            trackIDs: trackIDs, sourceTrackIDs: source, currentIndex: current, position: position,
            isShuffled: source != nil, repeatMode: "all", savedAt: savedAt
        )
    }

    // MARK: - Leaving out tracks that are gone

    @Test("Tracks no longer in the library are dropped; the current one keeps its position")
    func dropsMissing() throws {
        let kept = try #require(snapshot(["a", "x", "b", "c"], current: 2).keeping { $0 != "x" })
        #expect(kept.trackIDs == ["a", "b", "c"])
        #expect(kept.currentIndex == 1)
        #expect(kept.currentTrackID == "b")
        #expect(kept.position == 42)
        #expect(kept.repeatMode == "all")
    }

    @Test("If the current track is gone, the next one becomes current, from its start")
    func currentGone() throws {
        let kept = try #require(snapshot(["a", "b", "c", "d"], current: 1).keeping { $0 != "b" && $0 != "c" })
        #expect(kept.trackIDs == ["a", "d"])
        #expect(kept.currentTrackID == "d")
        #expect(kept.position == 0)
    }

    @Test("If nothing remains after the current track, the last remaining one becomes current")
    func nothingAfter() throws {
        let kept = try #require(snapshot(["a", "b", "c"], current: 2).keeping { $0 == "a" })
        #expect(kept.trackIDs == ["a"])
        #expect(kept.currentIndex == 0)
        #expect(kept.position == 0)
    }

    @Test("Nothing left means nothing to restore")
    func nothingLeft() {
        #expect(snapshot(["a", "b"], current: 0).keeping { _ in false } == nil)
    }

    @Test("The source order of a shuffled queue loses the same tracks")
    func shuffledSource() throws {
        let saved = snapshot(["c", "x", "a", "b"], source: ["a", "b", "c", "x"], current: 0)
        let kept = try #require(saved.keeping { $0 != "x" })
        #expect(kept.trackIDs == ["c", "a", "b"])
        #expect(kept.sourceTrackIDs == ["a", "b", "c"])
        #expect(kept.isShuffled)
    }

    // MARK: - Device or server

    @Test("The server's queue wins only if another app saved it later")
    func prefersServer() {
        let local = snapshot(["a"], current: 0)
        let later = savedAt.addingTimeInterval(60)
        let earlier = savedAt.addingTimeInterval(-60)
        func prefers(_ local: QueueSnapshot?, _ changed: Date?, by: String?, hasTracks: Bool = true) -> Bool {
            QueueSnapshot.prefersServer(
                local: local, serverChanged: changed, serverChangedBy: by, serverHasTracks: hasTracks, clientName: "NaviTunes"
            )
        }
        #expect(prefers(local, later, by: "Feishin"))
        #expect(!prefers(local, earlier, by: "Feishin"))
        // This app's own save is already on the device.
        #expect(!prefers(local, later, by: "NaviTunes"))
        #expect(!prefers(local, later, by: "Feishin", hasTracks: false))
        #expect(!prefers(local, nil, by: "Feishin"))
        // Nothing on the device: another app's queue is welcome.
        #expect(prefers(nil, earlier, by: "Feishin"))
        #expect(prefers(snapshot([], current: nil), earlier, by: nil))
    }

    @Test("A server queue becomes a snapshot with the device's shuffle and repeat")
    func fromServer() {
        let server = QueueSnapshot(
            serverTrackIDs: ["a", "b", "c"], currentTrackID: "b", positionMilliseconds: 61_500, changed: savedAt,
            isShuffled: true, repeatMode: "one"
        )
        #expect(server.currentIndex == 1)
        #expect(server.position == 61.5)
        #expect(server.sourceTrackIDs == nil)
        #expect(server.isShuffled)
        #expect(server.repeatMode == "one")
        #expect(server.savedAt == savedAt)

        let unknownCurrent = QueueSnapshot(
            serverTrackIDs: ["a", "b"], currentTrackID: "z", positionMilliseconds: 5000, changed: savedAt,
            isShuffled: false, repeatMode: "off"
        )
        #expect(unknownCurrent.currentIndex == 0)
        #expect(unknownCurrent.position == 0)
    }

    // MARK: - What goes to the server

    @Test("A long queue goes to the server as a window around the current track")
    func serverWindow() {
        let ids = (0..<5000).map { "t\($0)" }
        let window = snapshot(ids, current: 3000).serverWindow(limit: 1000)
        #expect(window.trackIDs.count == 1000)
        #expect(window.trackIDs.first == "t2900")
        #expect(window.currentTrackID == "t3000")

        let nearEnd = snapshot(ids, current: 4990).serverWindow(limit: 1000)
        #expect(nearEnd.trackIDs.last == "t4999")
        #expect(nearEnd.trackIDs.count == 1000)

        let short = snapshot(["a", "b"], current: 1).serverWindow(limit: 1000)
        #expect(short.trackIDs == ["a", "b"])
        #expect(short.currentTrackID == "b")
    }

    // MARK: - The file

    @Test("Saved and read back unchanged; an empty queue removes the file")
    func file() throws {
        let root = URL.temporaryDirectory.appending(path: "NaviTunesTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let file = QueueSnapshotFile(url: root.appending(path: "playqueue.json"))
        #expect(file.load() == nil)

        let saved = snapshot(["c", "a", "b"], source: ["a", "b", "c"], current: 1)
        #expect(file.save(saved))
        #expect(file.load() == saved)

        #expect(file.save(snapshot([], current: nil)))
        #expect(!FileManager.default.fileExists(atPath: file.url.path(percentEncoded: false)))
        #expect(file.load() == nil)
    }

    @Test("The file lives next to the server's mirror")
    func location() {
        let location = LibraryLocation(
            serverID: "abc", supportDirectory: URL(filePath: "/tmp/NaviTunes/abc"), cachesDirectory: URL(filePath: "/tmp/caches/abc")
        )
        #expect(QueueSnapshotFile(location: location).url.lastPathComponent == "playqueue.json")
        #expect(QueueSnapshotFile(location: location).url.deletingLastPathComponent().lastPathComponent == "abc")
    }
}
