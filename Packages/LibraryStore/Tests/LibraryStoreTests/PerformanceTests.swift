import Foundation
import NavidromeKit
import SwiftData
import Testing
@testable import LibraryStore

// Tempo-Messung mit einer großen, erzeugten Mediathek. Läuft nur auf Wunsch:
// `NAVITUNES_PERF=1 swift test --package-path Packages/LibraryStore --filter PerformanceTests`
// Die Zeiten enthalten kein Netzwerk; sie zeigen, was Dekodieren und Datenbank kosten.

@Suite("Tempo", .serialized, .enabled(if: ProcessInfo.processInfo.environment["NAVITUNES_PERF"] != nil))
struct PerformanceTests {
    private func measure<T>(_ label: String, _ work: () async throws -> T) async rethrows -> T {
        let clock = ContinuousClock()
        let start = clock.now
        let result = try await work()
        let elapsed = clock.now - start
        let milliseconds = Double(elapsed.components.seconds) * 1000 + Double(elapsed.components.attoseconds) / 1e15
        print("TEMPO \(label): \(String(format: "%.0f", milliseconds)) ms")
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

    @Test("50.000 Titel: Abgleich und typische Abfragen")
    func fiftyThousandTracks() async throws {
        // 500 Interpreten × 10 Alben × 10 Titel
        let fake = FakeLibrary.generated(artists: 500, albumsPerArtist: 10, tracksPerAlbum: 10)
        let harness = try Harness(fake)
        print("TEMPO Speicher vor dem Abgleich: \(Self.residentMegabytes()) MB")

        // Vergleichswert: nur Antworten erzeugen und dekodieren, ohne Datenbank.
        let decoded = try await measure("Nur laden und dekodieren, ohne Datenbank") {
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
        print("TEMPO Speicher nach dem Dekodieren: \(Self.residentMegabytes()) MB")

        let first = try await measure("Erster Abgleich (50.000 Titel, 5.000 Alben)") {
            try await harness.library.synchronize(using: harness.client) { report in
                if report.phase == .cleaningUp || (report.phase == .tracks && report.completed % 10_000 == 0) {
                    print("TEMPO   \(report.phase) \(report.completed): \(Self.residentMegabytes()) MB")
                }
            }
        }
        #expect(first.tracks.added == 50_000)
        #expect(first.albums.added == 5_000)
        print("TEMPO Speicher nach dem Abgleich: \(Self.residentMegabytes()) MB")

        let quick = try await measure("Abgleich ohne Scan") { try await harness.sync() }
        #expect(!quick.didSyncLibrary)

        harness.server.rescan()
        let unchanged = try await measure("Abgleich nach Scan ohne Änderungen") { try await harness.sync() }
        #expect(!unchanged.hasChanges)

        harness.server.rescan { library in
            library.tracks.removeLast(500)
            for index in 0..<500 { library.tracks[index].title += " (Remaster)" }
        }
        let changed = try await measure("Abgleich nach Scan mit 500 geänderten, 500 gelöschten Titeln") { try await harness.sync() }
        #expect(changed.tracks == .init(added: 0, updated: 500, removed: 500))

        let size = (try? FileManager.default.attributesOfItem(atPath: harness.location.storeURL.path)[.size] as? Int) ?? 0
        print("TEMPO Datenbank auf der Platte: \(size / 1_048_576) MB")

        // Abfragen, wie sie die Oberfläche stellen wird.
        let context = ModelContext(harness.library.container)

        let count = try await measure("Titel zählen") { try context.fetchCount(FetchDescriptor<LibraryTrack>()) }
        #expect(count == 49_500)

        let firstPage = try await measure("Erste 100 Titel, sortiert nach Interpret, Album, Nummer") {
            var descriptor = FetchDescriptor<LibraryTrack>(sortBy: [
                SortDescriptor(\.albumArtistSortName), SortDescriptor(\.albumSortName),
                SortDescriptor(\.discNumber), SortDescriptor(\.trackNumber),
            ])
            descriptor.fetchLimit = 100
            return try context.fetch(descriptor).count
        }
        #expect(firstPage == 100)

        let ids = try await measure("Alle Titel-IDs in Sortierreihenfolge (für die Titelliste)") {
            var descriptor = FetchDescriptor<LibraryTrack>(sortBy: [SortDescriptor(\.sortTitle)])
            descriptor.propertiesToFetch = [\.id]
            return try context.fetch(descriptor).count
        }
        #expect(ids == 49_500)

        let totalDuration = try await measure("Alle Titel vollständig laden") {
            try context.fetch(FetchDescriptor<LibraryTrack>(sortBy: [SortDescriptor(\.sortTitle)]))
                .reduce(0) { $0 + $1.duration }
        }
        #expect(totalDuration > 0)

        // So arbeitet die Oberfläche tatsächlich: einmal alles als einfache Werte, dann im Speicher.
        print("TEMPO Speicher vor den Zeilen: \(Self.residentMegabytes()) MB")
        let rows = try await measure("Alle Titel als Zeilen lesen") { try await harness.library.trackRows() }
        #expect(rows.count == 49_500)
        let albumRows = try await measure("Alle Alben als Zeilen lesen") { try await harness.library.albumRows() }
        #expect(albumRows.count == 5_000)
        print("TEMPO Speicher mit Zeilen: \(Self.residentMegabytes()) MB")

        let byArtist = try await measure("Zeilen sortieren nach Albuminterpret") { rows.sorted(using: TrackSort(.albumArtist)) }
        #expect(byArtist.count == rows.count)
        _ = try await measure("Zeilen sortieren nach Titel") { rows.sorted(using: TrackSort(.title)) }
        _ = try await measure("Zeilen sortieren nach Dauer, absteigend") { rows.sorted(using: TrackSort(.duration, order: .reverse)) }
        _ = try await measure("Sortierte Zeilen umsortieren nach Jahr") { byArtist.sorted(using: TrackSort(.year)) }

        let found = try await measure("Suche „artist 42 track 3“ in allen Zeilen") {
            TrackFilter(search: "artist 42 track 3").apply(to: byArtist)
        }
        #expect(!found.isEmpty)
        let oneLetter = try await measure("Suche „a“ (fast alles passt)") { TrackFilter(search: "a").apply(to: byArtist) }
        #expect(oneLetter.count == rows.count)
        let jazz = try await measure("Filter Genre Jazz") { TrackFilter(genre: "Jazz").apply(to: byArtist) }
        #expect(!jazz.isEmpty)

        let browser = try await measure("Spaltenbrowser aufbauen") { ColumnBrowser(albums: albumRows) }
        #expect(browser.genres.count == 8)
        let jazzArtists = try await measure("Spaltenbrowser: Interpreten eines Genres") { browser.artists(genre: "Jazz") }
        #expect(!jazzArtists.isEmpty)
        print("TEMPO Speicher nach dem Laden aller Titel: \(Self.residentMegabytes()) MB")

        let artistNeedle = SortKey.fold("Artist 123")
        let artistHits = try await measure("Sofortsuche „artist 123“ (Zählen)") {
            try context.fetchCount(FetchDescriptor<LibraryTrack>(predicate: #Predicate { $0.searchText.contains(artistNeedle) }))
        }
        #expect(artistHits == 100)

        let albumNeedle = SortKey.fold("album 7 of")
        let albumHits = try await measure("Sofortsuche „album 7 of“ (erste 200 Treffer, sortiert)") {
            var descriptor = FetchDescriptor<LibraryTrack>(
                predicate: #Predicate { $0.searchText.contains(albumNeedle) }, sortBy: [SortDescriptor(\.sortTitle)]
            )
            descriptor.fetchLimit = 200
            return try context.fetch(descriptor).count
        }
        #expect(albumHits == 200)

        let albumID = "al250-5"
        let albumTracks = try await measure("Titel eines Albums") {
            try context.fetch(FetchDescriptor<LibraryTrack>(
                predicate: #Predicate { $0.albumID == albumID }, sortBy: [SortDescriptor(\.trackNumber)]
            )).count
        }
        #expect(albumTracks == 10)

        let genreNeedle = LibraryTrack.genreFilter("Jazz")
        let genreHits = try await measure("Titel eines Genres (Zählen)") {
            try context.fetchCount(FetchDescriptor<LibraryTrack>(predicate: #Predicate { $0.genresJoined.contains(genreNeedle) }))
        }
        #expect(genreHits > 5_000)

        let albums = try await measure("Alle 5.000 Alben, sortiert nach Interpret und Jahr (Albumraster)") {
            try context.fetch(FetchDescriptor<LibraryAlbum>(sortBy: [SortDescriptor(\.artistSortName), SortDescriptor(\.year)])).count
        }
        #expect(albums == 5_000)
    }
}
