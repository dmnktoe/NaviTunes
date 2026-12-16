import Foundation
import NavidromeKit
import Testing
@testable import LibraryStore

@Suite("Cover-Cache")
struct CoverArtCacheTests {
    private func makeCache() throws -> (CoverArtCache, FakeNavidrome, Harness) {
        let harness = try Harness()
        return (CoverArtCache(client: harness.client, location: harness.location), harness.server, harness)
    }

    @Test("Zweiter Zugriff kommt von der Platte")
    func diskCache() async throws {
        let (cache, server, harness) = try makeCache()

        let first = try await cache.data(id: "al-1_abc", size: .grid)
        let second = try await cache.data(id: "al-1_abc", size: .grid)
        #expect(first == FakeNavidrome.coverData)
        #expect(second == first)
        #expect(server.count(of: "getCoverArt") == 1)

        // Auch ein neuer Cache (nach Neustart) findet die Datei.
        let restarted = CoverArtCache(client: harness.client, location: harness.location)
        _ = try await restarted.data(id: "al-1_abc", size: .grid)
        #expect(server.count(of: "getCoverArt") == 1)
        #expect(await restarted.diskUsage() == FakeNavidrome.coverData.count)
    }

    @Test("Verschiedene Größen und IDs sind verschiedene Einträge")
    func distinctEntries() async throws {
        let (cache, server, _) = try makeCache()
        _ = try await cache.data(id: "al-1_abc", size: .grid)
        _ = try await cache.data(id: "al-1_abc", size: .thumbnail)
        _ = try await cache.data(id: "al-1_abc", size: .original)
        _ = try await cache.data(id: "dc-1:2", size: .grid)
        #expect(server.count(of: "getCoverArt") == 4)
        #expect(await cache.diskUsage() == 4 * FakeNavidrome.coverData.count)
    }

    @Test("Gleichzeitige Anfragen nach demselben Cover lösen einen Abruf aus")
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

    @Test("Fehler werden nicht gespeichert, der nächste Versuch klappt")
    func errorsAreNotCached() async throws {
        let (cache, server, _) = try makeCache()
        server.fail("getCoverArt", onCall: 1)

        await #expect(throws: NavidromeError.self) { try await cache.data(id: "al-1_abc", size: .grid) }
        #expect(await cache.diskUsage() == 0)
        #expect(try await cache.data(id: "al-1_abc", size: .grid) == FakeNavidrome.coverData)
    }

    @Test("Dekodiertes Bild, beim zweiten Mal ohne Warten aus dem Speicher")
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

    @Test("Im Voraus laden holt nur, was fehlt, und doppelte IDs einmal")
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

        // Eine andere Größe ist ein anderer Eintrag.
        let thumbnails = await cache.prefetch(ids: ["al-1"], size: .thumbnail)
        #expect(thumbnails.downloaded == 1)
        #expect(server.count(of: "getCoverArt") == 4)
    }

    @Test("Im Voraus laden hält an der Obergrenze des Caches an")
    func prefetchStopsAtLimit() async throws {
        let (cache, server, _) = try makeCache()
        let size = FakeNavidrome.coverData.count

        let summary = await cache.prefetch(ids: ["a", "b", "c", "d"], size: .grid, byteLimit: 2 * size, concurrency: 1)
        #expect(summary.downloaded == 2)
        #expect(summary.stoppedAtLimit)
        #expect(!summary.isComplete)
        #expect(server.count(of: "getCoverArt") == 2)
        #expect(await cache.diskUsage() == 2 * size)

        // Schon voll: kein einziger Abruf mehr.
        let again = await cache.prefetch(ids: ["a", "b", "c", "d"], size: .grid, byteLimit: 2 * size, concurrency: 1)
        #expect(again.downloaded == 0)
        #expect(again.stoppedAtLimit)
        #expect(server.count(of: "getCoverArt") == 2)
    }

    @Test("Im Voraus laden zählt Fehlschläge und macht weiter")
    func prefetchCountsFailures() async throws {
        let (cache, server, _) = try makeCache()
        server.fail("getCoverArt", onCall: 1)

        let summary = await cache.prefetch(ids: ["a", "b", "c"], size: .grid, concurrency: 1)
        #expect(summary.failed == 1)
        #expect(summary.downloaded == 2)
        #expect(!summary.isComplete)
        #expect(!summary.wasInterrupted)

        // Der nächste Lauf holt das fehlende nach.
        let retry = await cache.prefetch(ids: ["a", "b", "c"], size: .grid, concurrency: 1)
        #expect(retry.downloaded == 1)
        #expect(retry.isComplete)
    }

    @Test("Aufräumen löscht zuerst, was am längsten nicht benutzt wurde")
    func prune() async throws {
        let (cache, server, harness) = try makeCache()
        let size = FakeNavidrome.coverData.count
        for id in ["alt", "mittel", "neu"] {
            _ = try await cache.data(id: id, size: .grid)
        }
        // Zugriffszeiten von Hand setzen, damit die Reihenfolge eindeutig ist.
        for (id, age) in [("alt", 3000.0), ("mittel", 2000.0), ("neu", 1000.0)] {
            let file = harness.location.coversDirectory.appending(path: CoverArtCache.key(id: id, size: .grid))
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSinceNow: -age)], ofItemAtPath: file.path
            )
        }

        // Ein Zugriff auf „alt“ macht es zum jüngsten.
        _ = try await cache.data(id: "alt", size: .grid)

        #expect(await cache.prune(toBytes: 10 * size) == 0)
        #expect(await cache.prune(toBytes: 2 * size) == 1)
        #expect(await cache.diskUsage() == 2 * size)

        server.resetLog()
        _ = try await cache.data(id: "alt", size: .grid)
        _ = try await cache.data(id: "neu", size: .grid)
        #expect(server.count(of: "getCoverArt") == 0, "„alt“ und „neu“ sind noch da")
        _ = try await cache.data(id: "mittel", size: .grid)
        #expect(server.count(of: "getCoverArt") == 1, "„mittel“ wurde weggeräumt")

        await cache.removeAll()
        #expect(await cache.diskUsage() == 0)
    }
}
