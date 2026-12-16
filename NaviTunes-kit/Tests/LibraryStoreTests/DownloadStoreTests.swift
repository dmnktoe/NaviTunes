import Foundation
import NavidromeKit
import Synchronization
import Testing
@testable import LibraryStore

/// The simulated server plus the `download` endpoint: answers with generated file contents and can
/// hold downloads back or let them fail. Everything else goes to `FakeNavidrome`.
final class DownloadServer: HTTPTransport {
    private struct State: Sendable {
        var isHeld = false
        var failing: Set<String> = []
        var active = 0
        var maxActive = 0
        var requested: [String] = []
    }

    let base: FakeNavidrome
    private let state = Mutex(State())

    init(base: FakeNavidrome) {
        self.base = base
    }

    /// Contents of a track's file: depends on the ID, so mix-ups show.
    static func contents(of id: String) -> Data {
        Data((0..<1000).map { UInt8(truncatingIfNeeded: $0 &+ id.utf8.count &* 7) })
    }

    func hold() { state.withLock { $0.isHeld = true } }
    func release() { state.withLock { $0.isHeld = false } }
    func fail(_ id: String) { _ = state.withLock { $0.failing.insert(id) } }
    func recover(_ id: String) { _ = state.withLock { $0.failing.remove(id) } }

    var active: Int { state.withLock { $0.active } }
    var maxActive: Int { state.withLock { $0.maxActive } }
    var requested: [String] { state.withLock { $0.requested } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url ?? URL(filePath: "/")
        guard url.deletingPathExtension().lastPathComponent == "download" else {
            return try await base.send(request)
        }
        let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "id" }?.value ?? ""
        state.withLock {
            $0.active += 1
            $0.maxActive = max($0.maxActive, $0.active)
            $0.requested.append(id)
        }
        defer { state.withLock { $0.active -= 1 } }

        while state.withLock({ $0.isHeld }) {
            try await Task.sleep(for: .milliseconds(5))
        }
        if state.withLock({ $0.failing.contains(id) }) {
            throw URLError(.notConnectedToInternet)
        }
        let response = HTTPURLResponse(
            url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "audio/flac"]
        )!
        return (Self.contents(of: id), response)
    }
}

@Suite("Downloads")
struct DownloadStoreTests {
    private struct Setup {
        let harness: Harness
        let server: DownloadServer
        let client: SubsonicClient
        let store: DownloadStore
    }

    private func makeStore() throws -> Setup {
        let harness = try Harness()
        let server = DownloadServer(base: harness.server)
        let client = SubsonicClient(configuration: Harness.configuration, transport: server)
        return Setup(harness: harness, server: server, client: client, store: DownloadStore(client: client, location: harness.location))
    }

    private static func request(_ id: String, suffix: String = "flac") -> DownloadStore.Request {
        DownloadStore.Request(trackID: id, suffix: suffix, size: 1000)
    }

    /// Waits up to five seconds for a condition.
    private func eventually(_ condition: () async -> Bool) async -> Bool {
        for _ in 0..<500 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    private func visibleFiles(in directory: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? [])
            .filter { !$0.hasPrefix(".") }
            .sorted()
    }

    @Test("Downloaded files are named after the track and answered without waiting")
    func downloads() async throws {
        let setup = try makeStore()
        let store = setup.store
        await store.enqueue([Self.request("t1"), Self.request("t9", suffix: "MP3")])

        #expect(await eventually { store.downloadedIDs == ["t1", "t9"] })
        #expect(store.isDownloaded("t1"))
        #expect(!store.isDownloaded("t2"))
        let file = try #require(store.localURL(for: "t1"))
        #expect(file.lastPathComponent == "t1.flac")
        #expect(try Data(contentsOf: file) == DownloadServer.contents(of: "t1"))
        #expect(store.localURL(for: "t9")?.lastPathComponent == "t9.mp3")
        #expect(store.totalBytes == 2000)
        #expect(visibleFiles(in: store.directory) == ["t1.flac", "t9.flac"])
    }

    @Test("Updates report queued, downloading and downloaded")
    func updates() async throws {
        let setup = try makeStore()
        let store = setup.store
        let updates = store.updates()
        await store.enqueue([Self.request("t1")])

        var states: [DownloadStore.State] = []
        for await update in updates where update.trackID == "t1" {
            states.append(update.state)
            if update.state == .downloaded { break }
        }
        let sawProgress = states.contains { state in
            if case .downloading = state { return true }
            return false
        }
        #expect(states.first == .queued)
        #expect(sawProgress)
        #expect(states.last == .downloaded)
    }

    @Test("Two downloads run at a time")
    func concurrency() async throws {
        let setup = try makeStore()
        let store = setup.store
        setup.server.hold()
        await store.enqueue(["t1", "t2", "t3", "t4", "t5"].map { Self.request($0) })

        #expect(await eventually { setup.server.active == 2 })
        try await Task.sleep(for: .milliseconds(50))
        #expect(setup.server.active == 2)
        #expect(store.downloadedIDs.isEmpty)

        setup.server.release()
        #expect(await eventually { store.downloadedIDs.count == 5 })
        #expect(setup.server.maxActive == 2)
        #expect(setup.server.requested.sorted() == ["t1", "t2", "t3", "t4", "t5"])
    }

    @Test("Downloaded, queued and running tracks are not requested twice")
    func noDuplicates() async throws {
        let setup = try makeStore()
        let store = setup.store
        await store.enqueue([Self.request("t1")])
        #expect(await eventually { store.isDownloaded("t1") })

        setup.server.hold()
        await store.enqueue([Self.request("t1"), Self.request("t2"), Self.request("t2")])
        await store.enqueue([Self.request("t2")])
        setup.server.release()
        #expect(await eventually { store.isDownloaded("t2") })
        #expect(setup.server.requested == ["t1", "t2"])
    }

    @Test("The index is rebuilt after a restart; unfinished files are discarded")
    func restart() async throws {
        let setup = try makeStore()
        await setup.store.enqueue([Self.request("t1"), Self.request("t2")])
        #expect(await eventually { setup.store.downloadedIDs.count == 2 })

        // An unfinished download from the earlier run.
        let incoming = setup.store.directory.appending(path: ".incoming")
        try FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: incoming.appending(path: "partial"))

        let restarted = DownloadStore(client: setup.client, location: setup.harness.location)
        #expect(restarted.downloadedIDs == ["t1", "t2"])
        #expect(restarted.totalBytes == 2000)
        #expect(restarted.localURL(for: "t2")?.lastPathComponent == "t2.flac")
        #expect(!FileManager.default.fileExists(atPath: incoming.path))
    }

    @Test("Cancelling stops the download and leaves no file")
    func cancel() async throws {
        let setup = try makeStore()
        let store = setup.store
        setup.server.hold()
        await store.enqueue([Self.request("t1"), Self.request("t2"), Self.request("t3")])
        #expect(await eventually { setup.server.active == 2 })

        await store.cancel(["t1", "t3"])
        #expect(await eventually { setup.server.active <= 1 })
        setup.server.release()

        #expect(await eventually { store.isDownloaded("t2") })
        try await Task.sleep(for: .milliseconds(50))
        #expect(store.downloadedIDs == ["t2"])
        #expect(!setup.server.requested.contains("t3"))
        #expect(visibleFiles(in: store.directory) == ["t2.flac"])
        let incoming = store.directory.appending(path: ".incoming")
        #expect(visibleFiles(in: incoming).isEmpty)
        #expect(await store.transfers().isEmpty)
    }

    @Test("A failed download reports a reason, leaves nothing behind and can be retried")
    func failure() async throws {
        let setup = try makeStore()
        let store = setup.store
        setup.server.fail("t2")
        let updates = store.updates()
        await store.enqueue([Self.request("t2")])

        var reason: String?
        for await update in updates where update.trackID == "t2" {
            if case .failed(let message) = update.state {
                reason = message
                break
            }
        }
        #expect(reason?.isEmpty == false)
        #expect(!store.isDownloaded("t2"))
        #expect(visibleFiles(in: store.directory).isEmpty)
        #expect(await store.transfers()["t2"] == .failed(reason ?? ""))

        setup.server.recover("t2")
        await store.enqueue([Self.request("t2")])
        #expect(await eventually { store.isDownloaded("t2") })
        #expect(await store.transfers().isEmpty)
    }

    @Test("Removing deletes the files")
    func remove() async throws {
        let setup = try makeStore()
        let store = setup.store
        await store.enqueue(["t1", "t2", "t3"].map { Self.request($0) })
        #expect(await eventually { store.downloadedIDs.count == 3 })

        await store.remove(["t2"])
        #expect(store.downloadedIDs == ["t1", "t3"])
        #expect(visibleFiles(in: store.directory) == ["t1.flac", "t3.flac"])
        #expect(store.totalBytes == 2000)

        await store.removeAll()
        #expect(store.downloadedIDs.isEmpty)
        #expect(store.totalBytes == 0)
        #expect(visibleFiles(in: store.directory).isEmpty)
    }

    @Test("Tracks that left the library are pruned after a sync")
    func prune() async throws {
        let setup = try makeStore()
        let store = setup.store
        try await setup.harness.library.synchronize(using: setup.client)
        await store.enqueue(["t1", "t2", "t9"].map { Self.request($0) })
        #expect(await eventually { store.downloadedIDs.count == 3 })

        setup.harness.server.rescan { library in
            library.tracks.removeAll { $0.id == "t2" }
        }
        try await setup.harness.library.synchronize(using: setup.client)
        let remaining = Set(try setup.harness.tracks().map(\.id))
        #expect(!remaining.contains("t2"))

        let removed = await store.prune(keeping: remaining)
        #expect(removed == 1)
        #expect(store.downloadedIDs == ["t1", "t9"])
        #expect(visibleFiles(in: store.directory) == ["t1.flac", "t9.flac"])
    }

    @Test("File names keep any track ID readable")
    func fileNames() {
        for id in ["t1", "a/b.c:d", "ü ber", "-_x", "%41"] {
            let name = DownloadStore.fileName(trackID: id, suffix: "Flac")
            #expect(!name.contains("/"))
            #expect(name.hasSuffix(".flac"))
            #expect(DownloadStore.trackID(fileName: name) == id)
        }
        #expect(DownloadStore.fileName(trackID: "t1", suffix: "") == "t1")
        #expect(DownloadStore.trackID(fileName: "t1") == "t1")
    }
}
