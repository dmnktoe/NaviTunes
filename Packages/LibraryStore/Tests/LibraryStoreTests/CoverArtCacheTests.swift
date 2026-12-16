import Foundation
import NavidromeKit
import Testing
@testable import LibraryStore

@Suite("Cover cache")
struct CoverArtCacheTests {
    private func makeCache() throws -> (CoverArtCache, FakeNavidrome, Harness) {
        let harness = try Harness()
        return (CoverArtCache(client: harness.client, location: harness.location), harness.server, harness)
    }

    @Test("Second access comes from disk")
    func diskCache() async throws {
        let (cache, server, harness) = try makeCache()

        let first = try await cache.data(id: "al-1_abc", size: .grid)
        let second = try await cache.data(id: "al-1_abc", size: .grid)
        #expect(first == FakeNavidrome.coverData)
        #expect(second == first)
        #expect(server.count(of: "getCoverArt") == 1)

        // A new cache (after a restart) finds the file too.
        let restarted = CoverArtCache(client: harness.client, location: harness.location)
        _ = try await restarted.data(id: "al-1_abc", size: .grid)
        #expect(server.count(of: "getCoverArt") == 1)
        #expect(await restarted.diskUsage() == FakeNavidrome.coverData.count)
    }

    @Test("Different sizes and IDs are different entries")
    func distinctEntries() async throws {
        let (cache, server, _) = try makeCache()
        _ = try await cache.data(id: "al-1_abc", size: .grid)
        _ = try await cache.data(id: "al-1_abc", size: .thumbnail)
        _ = try await cache.data(id: "al-1_abc", size: .original)
        _ = try await cache.data(id: "dc-1:2", size: .grid)
        #expect(server.count(of: "getCoverArt") == 4)
        #expect(await cache.diskUsage() == 4 * FakeNavidrome.coverData.count)
    }

    @Test("Concurrent requests for the same cover trigger one fetch")
    func deduplicatesInFlight() async throws {
        let (cache, server, _) = try makeCache()
        server.setDelay(.milliseconds(30))

        try await withThrowingTaskGroup(of: Data.self) { group in
            for _ in 0..<20 {
                group.addTask { try await cache.data(id: "al-1_abc", size: .grid) }
            }
            for try await data in group {
                #expect(data == FakeNavidrome.coverData)
            }
        }
        #expect(server.count(of: "getCoverArt") == 1)
    }

    @Test("Errors are not cached, the next attempt succeeds")
    func errorsAreNotCached() async throws {
        let (cache, server, _) = try makeCache()
        server.fail("getCoverArt", onCall: 1)

        await #expect(throws: NavidromeError.self) { try await cache.data(id: "al-1_abc", size: .grid) }
        #expect(await cache.diskUsage() == 0)
        #expect(try await cache.data(id: "al-1_abc", size: .grid) == FakeNavidrome.coverData)
    }

    @Test("Decoded image, from memory without waiting the second time")
    func decodedImage() async throws {
        let (cache, server, _) = try makeCache()
        #expect(cache.cachedImage(id: "al-1_abc", size: .grid) == nil)

        let image = try await cache.image(id: "al-1_abc", size: .grid)
        #expect(image.width == 8)
        #expect(image.height == 8)
        #expect(cache.cachedImage(id: "al-1_abc", size: .grid) === image)
        _ = try await cache.image(id: "al-1_abc", size: .grid)
        #expect(server.count(of: "getCoverArt") == 1)
    }

    @Test("Prefetching fetches only what is missing, and duplicate IDs once")
    func prefetch() async throws {
        let (cache, server, _) = try makeCache()
        _ = try await cache.data(id: "al-1", size: .grid)

        let first = await cache.prefetch(ids: ["al-1", "al-2", "al-3", "al-2"], size: .grid)
        #expect(first.requested == 3)
        #expect(first.alreadyCached == 1)
        #expect(first.downloaded == 2)
        #expect(first.failed == 0)
        #expect(first.isComplete)
        #expect(server.count(of: "getCoverArt") == 3)

        let second = await cache.prefetch(ids: ["al-1", "al-2", "al-3"], size: .grid)
        #expect(second.alreadyCached == 3)
        #expect(second.downloaded == 0)
        #expect(server.count(of: "getCoverArt") == 3)

        // A different size is a different entry.
        let thumbnails = await cache.prefetch(ids: ["al-1"], size: .thumbnail)
        #expect(thumbnails.downloaded == 1)
        #expect(server.count(of: "getCoverArt") == 4)
    }

    @Test("Prefetching stops at the cache's upper limit")
    func prefetchStopsAtLimit() async throws {
        let (cache, server, _) = try makeCache()
        let size = FakeNavidrome.coverData.count

        let summary = await cache.prefetch(ids: ["a", "b", "c", "d"], size: .grid, byteLimit: 2 * size, concurrency: 1)
        #expect(summary.downloaded == 2)
        #expect(summary.stoppedAtLimit)
        #expect(!summary.isComplete)
        #expect(server.count(of: "getCoverArt") == 2)
        #expect(await cache.diskUsage() == 2 * size)

        // Already full: not a single fetch more.
        let again = await cache.prefetch(ids: ["a", "b", "c", "d"], size: .grid, byteLimit: 2 * size, concurrency: 1)
        #expect(again.downloaded == 0)
        #expect(again.stoppedAtLimit)
        #expect(server.count(of: "getCoverArt") == 2)
    }

    @Test("Prefetching counts failures and carries on")
    func prefetchCountsFailures() async throws {
        let (cache, server, _) = try makeCache()
        server.fail("getCoverArt", onCall: 1)

        let summary = await cache.prefetch(ids: ["a", "b", "c"], size: .grid, concurrency: 1)
        #expect(summary.failed == 1)
        #expect(summary.downloaded == 2)
        #expect(!summary.isComplete)
        #expect(!summary.wasInterrupted)

        // The next run fetches the missing one.
        let retry = await cache.prefetch(ids: ["a", "b", "c"], size: .grid, concurrency: 1)
        #expect(retry.downloaded == 1)
        #expect(retry.isComplete)
    }

    @Test("Pruning deletes the least recently used first")
    func prune() async throws {
        let (cache, server, harness) = try makeCache()
        let size = FakeNavidrome.coverData.count
        for id in ["old", "middle", "new"] {
            _ = try await cache.data(id: id, size: .grid)
        }
        // Set access times by hand so the order is unambiguous.
        for (id, age) in [("old", 3000.0), ("middle", 2000.0), ("new", 1000.0)] {
            let file = harness.location.coversDirectory.appending(path: CoverArtCache.key(id: id, size: .grid))
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSinceNow: -age)], ofItemAtPath: file.path
            )
        }

        // Accessing "old" makes it the most recent.
        _ = try await cache.data(id: "old", size: .grid)

        #expect(await cache.prune(toBytes: 10 * size) == 0)
        #expect(await cache.prune(toBytes: 2 * size) == 1)
        #expect(await cache.diskUsage() == 2 * size)

        server.resetLog()
        _ = try await cache.data(id: "old", size: .grid)
        _ = try await cache.data(id: "new", size: .grid)
        #expect(server.count(of: "getCoverArt") == 0, "\"old\" and \"new\" are still there")
        _ = try await cache.data(id: "middle", size: .grid)
        #expect(server.count(of: "getCoverArt") == 1, "\"middle\" was removed")

        await cache.removeAll()
        #expect(await cache.diskUsage() == 0)
    }
}
