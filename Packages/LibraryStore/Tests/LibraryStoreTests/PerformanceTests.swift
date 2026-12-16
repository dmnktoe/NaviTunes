import Foundation
import NavidromeKit
import SwiftData
import Testing
@testable import LibraryStore

// Speed measurement with a large, generated library. Runs only on request:
// `NAVITUNES_PERF=1 swift test --package-path Packages/LibraryStore --filter PerformanceTests`
// The times include no network; they show what decoding and the database cost.

@Suite("Performance", .serialized, .enabled(if: ProcessInfo.processInfo.environment["NAVITUNES_PERF"] != nil))
struct PerformanceTests {
    private func measure<T>(_ label: String, _ work: () async throws -> T) async rethrows -> T {
        let clock = ContinuousClock()
        let start = clock.now
        let result = try await work()
        let elapsed = clock.now - start
        let milliseconds = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
        print("PERF \(label): \(String(format: "%.0f", milliseconds)) ms")
        return result
    }

    private static func residentMegabytes() -> Int {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.resident_size) / 1_048_576 : -1
    }

    @Test("50,000 tracks: sync and typical queries")
    func fiftyThousandTracks() async throws {
        // 500 artists × 10 albums × 10 tracks
        let fake = FakeLibrary.generated(artists: 500, albumsPerArtist: 10, tracksPerAlbum: 10)
        let harness = try Harness(fake)
        print("PERF Memory before sync: \(Self.residentMegabytes()) MB")

        // Baseline: only generate and decode responses, without the database.
        let decoded = try await measure("Load and decode only, without database") {
            var offset = 0
            while true {
                let page = try await harness.client.search("", artistCount: 0, albumCount: 0, songCount: 500, songOffset: offset).songs
                if page.isEmpty { break }
                offset += page.count
            }
            return offset
        }
        #expect(decoded == 50_000)
        harness.server.resetLog()
        print("PERF Memory after decoding: \(Self.residentMegabytes()) MB")

        let first = try await measure("First sync (50,000 tracks, 5,000 albums)") {
            try await harness.library.synchronize(using: harness.client) { report in
                if report.phase == .cleaningUp || (report.phase == .tracks && report.completed % 10_000 == 0) {
                    print("PERF   \(report.phase) \(report.completed): \(Self.residentMegabytes()) MB")
                }
            }
        }
        #expect(first.tracks.added == 50_000)
        #expect(first.albums.added == 5_000)
        print("PERF Memory after sync: \(Self.residentMegabytes()) MB")

        let quick = try await measure("Sync without scan") { try await harness.sync() }
        #expect(!quick.didSyncLibrary)

        harness.server.rescan()
        let unchanged = try await measure("Sync after scan without changes") { try await harness.sync() }
        #expect(!unchanged.hasChanges)

        harness.server.rescan { library in
            library.tracks.removeLast(500)
            for index in 0..<500 { library.tracks[index].title += " (Remaster)" }
        }
        let changed = try await measure("Sync after scan with 500 changed, 500 deleted tracks") { try await harness.sync() }
        #expect(changed.tracks == .init(added: 0, updated: 500, removed: 500))

        let size = (try? FileManager.default.attributesOfItem(atPath: harness.location.storeURL.path)[.size] as? Int) ?? 0
        print("PERF Database on disk: \(size / 1_048_576) MB")

        // Queries as the UI will make them.
        let context = ModelContext(harness.library.container)

        let count = try await measure("Count tracks") { try context.fetchCount(FetchDescriptor<LibraryTrack>()) }
        #expect(count == 49_500)

        let firstPage = try await measure("First 100 tracks, sorted by artist, album, number") {
            var descriptor = FetchDescriptor<LibraryTrack>(sortBy: [
                SortDescriptor(\.albumArtistSortName), SortDescriptor(\.albumSortName),
                SortDescriptor(\.discNumber), SortDescriptor(\.trackNumber),
            ])
            descriptor.fetchLimit = 100
            return try context.fetch(descriptor).count
        }
        #expect(firstPage == 100)

        let ids = try await measure("All track IDs in sort order (for the track list)") {
            var descriptor = FetchDescriptor<LibraryTrack>(sortBy: [SortDescriptor(\.sortTitle)])
            descriptor.propertiesToFetch = [\.id]
            return try context.fetch(descriptor).count
        }
        #expect(ids == 49_500)

        let totalDuration = try await measure("Load all tracks completely") {
            try context.fetch(FetchDescriptor<LibraryTrack>(sortBy: [SortDescriptor(\.sortTitle)]))
                .reduce(0) { $0 + $1.duration }
        }
        #expect(totalDuration > 0)

        // This is how the UI actually works: everything once as plain values, then in memory.
        print("PERF Memory before rows: \(Self.residentMegabytes()) MB")
        let rows = try await measure("Read all tracks as rows") { try await harness.library.trackRows() }
        #expect(rows.count == 49_500)
        let albumRows = try await measure("Read all albums as rows") { try await harness.library.albumRows() }
        #expect(albumRows.count == 5_000)
        print("PERF Memory with rows: \(Self.residentMegabytes()) MB")

        let byArtist = try await measure("Sort rows by album artist") { rows.sorted(using: TrackSort(.albumArtist)) }
        #expect(byArtist.count == rows.count)
        _ = try await measure("Sort rows by title") { rows.sorted(using: TrackSort(.title)) }
        _ = try await measure("Sort rows by duration, descending") { rows.sorted(using: TrackSort(.duration, order: .reverse)) }
        _ = try await measure("Re-sort sorted rows by year") { byArtist.sorted(using: TrackSort(.year)) }

        let found = try await measure("Search \"artist 42 track 3\" in all rows") {
            TrackFilter(search: "artist 42 track 3").apply(to: byArtist)
        }
        #expect(!found.isEmpty)
        let oneLetter = try await measure("Search \"a\" (almost everything matches)") { TrackFilter(search: "a").apply(to: byArtist) }
        #expect(oneLetter.count == rows.count)
        let jazz = try await measure("Filter Genre Jazz") { TrackFilter(genre: "Jazz").apply(to: byArtist) }
        #expect(!jazz.isEmpty)

        let browser = try await measure("Build column browser") { ColumnBrowser(albums: albumRows) }
        #expect(browser.genres.count == 8)
        let jazzArtists = try await measure("Column browser: artists of a genre") { browser.artists(genre: "Jazz") }
        #expect(!jazzArtists.isEmpty)
        print("PERF Memory after loading all tracks: \(Self.residentMegabytes()) MB")

        let artistNeedle = SortKey.fold("Artist 123")
        let artistHits = try await measure("Instant search \"artist 123\" (count)") {
            try context.fetchCount(FetchDescriptor<LibraryTrack>(predicate: #Predicate { $0.searchText.contains(artistNeedle) }))
        }
        #expect(artistHits == 100)

        let albumNeedle = SortKey.fold("album 7 of")
        let albumHits = try await measure("Instant search \"album 7 of\" (first 200 hits, sorted)") {
            var descriptor = FetchDescriptor<LibraryTrack>(
                predicate: #Predicate { $0.searchText.contains(albumNeedle) }, sortBy: [SortDescriptor(\.sortTitle)]
            )
            descriptor.fetchLimit = 200
            return try context.fetch(descriptor).count
        }
        #expect(albumHits == 200)

        let albumID = "al250-5"
        let albumTracks = try await measure("Tracks of an album") {
            try context.fetch(FetchDescriptor<LibraryTrack>(
                predicate: #Predicate { $0.albumID == albumID }, sortBy: [SortDescriptor(\.trackNumber)]
            )).count
        }
        #expect(albumTracks == 10)

        let genreNeedle = LibraryTrack.genreFilter("Jazz")
        let genreHits = try await measure("Tracks of a genre (count)") {
            try context.fetchCount(FetchDescriptor<LibraryTrack>(predicate: #Predicate { $0.genresJoined.contains(genreNeedle) }))
        }
        #expect(genreHits > 5_000)

        let albums = try await measure("All 5,000 albums, sorted by artist and year (album grid)") {
            try context.fetch(FetchDescriptor<LibraryAlbum>(sortBy: [SortDescriptor(\.artistSortName), SortDescriptor(\.year)])).count
        }
        #expect(albums == 5_000)
    }
}
