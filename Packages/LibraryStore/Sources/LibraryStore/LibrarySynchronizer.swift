import Foundation
import NavidromeKit
import SwiftData

/// Gleicht den lokalen Spiegel mit dem Server ab.
///
/// Der Ablauf wechselt zwischen Netzwerk (wartet) und Datenbank (kurze, in sich geschlossene
/// Schreibschritte mit jeweils eigenem `ModelContext`). Dadurch bleibt der Speicherbedarf auch bei
/// großen Mediatheken klein, und ein abgebrochener Abgleich hinterlässt nur vollständige Seiten.
actor LibrarySynchronizer {
    let container: ModelContainer
    private let pageSize: Int
    /// Wann welche Wiedergabeliste zuletzt von der App selbst geändert wurde (Zählerstand).
    private var playlistEdits: [String: Int] = [:]
    private var playlistEditCount = 0
    /// Bewertungen und Favoriten, die die App selbst geschrieben hat. Ein Abgleich, der seine Daten
    /// davor geholt hat, darf sie nicht mit dem älteren Stand überschreiben.
    var trackEdits: [String: TrackEdit] = [:]
    var trackEditCount = 0

    init(container: ModelContainer, pageSize: Int) {
        self.container = container
        self.pageSize = max(1, pageSize)
    }

    // MARK: - Ablauf

    func run(client: SubsonicClient, mode: SyncMode, progress: SyncProgressHandler?) async throws -> SyncSummary {
        let clock = ContinuousClock()
        let started = clock.now
        var summary = SyncSummary()
        let trackEditsAtStart = trackEditCount

        progress?(SyncProgress(phase: .checking))
        let server = try await client.ping()
        // Vor dem Laden gemerkt: Scannt der Server währenddessen erneut, fällt das beim nächsten Abgleich auf.
        let scan = try await client.scanStatus()
        let known = try readState()

        let needsLibrary = mode == .full
            || known.lastFullSync == nil
            || scan.lastScan == nil
            || known.lastScan != scan.lastScan

        var totals: LibraryTotals?
        var articles: [String]?
        if needsLibrary {
            let result = try await syncLibrary(client: client, expectedTracks: scan.count, progress: progress)
            summary.didSyncLibrary = true
            summary.artists = result.artists
            summary.albums = result.albums
            summary.tracks = result.tracks
            totals = result.totals
            articles = result.articles
        }

        summary.playlists = try await syncPlaylists(client: client, progress: progress)

        if !needsLibrary {
            // Favoriten ändern sich ohne Scan; beim vollständigen Abgleich stecken sie schon in den Daten.
            progress?(SyncProgress(phase: .favorites))
            summary.favoritesChanged = try applyFavorites(try await client.starred())
        }

        // Was die App währenddessen selbst bewertet oder markiert hat, ist neuer als alles eben Geladene.
        try reapplyTrackEdits(since: trackEditsAtStart)

        let now = Date()
        try updateState { state in
            state.lastSync = now
            state.serverVersion = server.serverVersion
            if needsLibrary {
                state.lastScan = scan.lastScan
                state.lastFullSync = now
            }
            if let totals {
                state.artistCount = totals.artists
                state.albumCount = totals.albums
                state.trackCount = totals.tracks
                state.totalDuration = totals.duration
                state.totalSize = totals.size
                let formats = totals.formats.sorted { $0.key < $1.key }
                state.formatNames = formats.map(\.key)
                state.formatTrackCounts = formats.map(\.value.count)
                state.formatSizes = formats.map(\.value.size)
            }
            if let articles {
                state.ignoredArticles = articles.joined(separator: " ")
            }
        }

        summary.duration = clock.now - started
        return summary
    }

    // MARK: - Mediathek

    private struct LibraryTotals {
        var artists = 0
        var albums = 0
        var tracks = 0
        var duration = 0
        var size = 0
        /// Dateiendung → Anzahl und Bytes
        var formats: [String: (count: Int, size: Int)] = [:]
    }

    private struct LibraryResult {
        var artists = SyncSummary.Changes()
        var albums = SyncSummary.Changes()
        var tracks = SyncSummary.Changes()
        var totals = LibraryTotals()
        var articles: [String] = []
    }

    private func syncLibrary(
        client: SubsonicClient,
        expectedTracks: Int,
        progress: SyncProgressHandler?
    ) async throws -> LibraryResult {
        var result = LibraryResult()
        var lookups = SyncLookups()

        // Interpreten: eine Anfrage.
        progress?(SyncProgress(phase: .artists))
        let index = try await client.artists()
        let artists = index.artists
        lookups.articles = index.ignoredArticles
        result.articles = index.ignoredArticles
        for artist in artists {
            lookups.artistSortNames[artist.id] = SortKey.make(artist.sortName ?? artist.name, ignoring: lookups.articles)
        }
        for chunk in artists.chunked(into: pageSize) {
            result.artists += try upsertArtists(chunk, articles: lookups.articles)
        }
        result.totals.artists = artists.count

        try replaceGenres(try await client.genres())

        // Alben: seitenweise bis zur ersten leeren Seite. (Eine kurze Seite ist kein sicheres Ende,
        // weil der Server die Seitengröße begrenzen darf.)
        var seenAlbums = Set<String>()
        var offset = 0
        while true {
            try Task.checkCancellation()
            let page = try await client.albumList(.alphabeticalByName, size: pageSize, offset: offset)
            if page.isEmpty { break }
            offset += page.count
            let fresh = page.filter { seenAlbums.insert($0.id).inserted }
            for album in fresh {
                lookups.albums[album.id] = AlbumLookup(album, articles: lookups.articles)
            }
            result.albums += try upsertAlbums(fresh, lookups: lookups)
            progress?(SyncProgress(phase: .albums, completed: seenAlbums.count))
        }
        result.totals.albums = seenAlbums.count

        // Titel: Suche mit leerem Text liefert alle.
        var seenTracks = Set<String>()
        offset = 0
        while true {
            try Task.checkCancellation()
            let page = try await client.search(
                "", artistCount: 0, albumCount: 0, songCount: pageSize, songOffset: offset
            ).songs
            if page.isEmpty { break }
            offset += page.count
            let fresh = page.filter { seenTracks.insert($0.id).inserted }
            for song in fresh {
                result.totals.duration += song.duration
                result.totals.size += Int(song.size ?? 0)
                let format = (song.suffix ?? "").lowercased()
                let usage = result.totals.formats[format] ?? (0, 0)
                result.totals.formats[format] = (usage.count + 1, usage.size + Int(song.size ?? 0))
            }
            result.tracks += try upsertTracks(fresh, lookups: lookups)
            progress?(SyncProgress(
                phase: .tracks, completed: seenTracks.count, total: max(expectedTracks, seenTracks.count)
            ))
        }
        result.totals.tracks = seenTracks.count

        // Erst jetzt, nachdem alles vollständig geladen ist, verschwindet, was es auf dem Server nicht mehr gibt.
        progress?(SyncProgress(phase: .cleaningUp))
        result.tracks.removed = try removeStale(LibraryTrack.self, id: \.id, keeping: seenTracks)
        result.albums.removed = try removeStale(LibraryAlbum.self, id: \.id, keeping: seenAlbums)
        result.artists.removed = try removeStale(LibraryArtist.self, id: \.id, keeping: Set(artists.map(\.id)))
        return result
    }

    private func upsertArtists(_ artists: [Artist], articles: [String]) throws -> SyncSummary.Changes {
        // Der Pool gibt die Zwischenobjekte der Datenbank nach jeder Seite frei.
        return try autoreleasepool {
            let context = makeContext()
            let ids = artists.map(\.id)
            var rows = Dictionary(
                try context.fetch(FetchDescriptor<LibraryArtist>(predicate: #Predicate { ids.contains($0.id) }))
                    .map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            var changes = SyncSummary.Changes()
            for artist in artists {
                if let row = rows[artist.id] {
                    if row.apply(artist, articles: articles) { changes.updated += 1 }
                } else {
                    let row = LibraryArtist(id: artist.id)
                    row.apply(artist, articles: articles)
                    context.insert(row)
                    rows[artist.id] = row
                    changes.added += 1
                }
            }
            try context.save()
            return changes
        }
    }

    private func upsertAlbums(_ albums: [Album], lookups: SyncLookups) throws -> SyncSummary.Changes {
        guard !albums.isEmpty else { return SyncSummary.Changes() }
        // Der Pool gibt die Zwischenobjekte der Datenbank nach jeder Seite frei.
        return try autoreleasepool {
            let context = makeContext()
            let ids = albums.map(\.id)
            let rows = Dictionary(
                try context.fetch(FetchDescriptor<LibraryAlbum>(predicate: #Predicate { ids.contains($0.id) }))
                    .map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            var changes = SyncSummary.Changes()
            for album in albums {
                if let row = rows[album.id] {
                    if row.apply(album, lookups: lookups) { changes.updated += 1 }
                } else {
                    let row = LibraryAlbum(id: album.id)
                    row.apply(album, lookups: lookups)
                    context.insert(row)
                    changes.added += 1
                }
            }
            try context.save()
            return changes
        }
    }

    private func upsertTracks(_ songs: [Song], lookups: SyncLookups) throws -> SyncSummary.Changes {
        guard !songs.isEmpty else { return SyncSummary.Changes() }
        // Der Pool gibt die Zwischenobjekte der Datenbank nach jeder Seite frei.
        return try autoreleasepool {
            let context = makeContext()
            let ids = songs.map(\.id)
            let rows = Dictionary(
                try context.fetch(FetchDescriptor<LibraryTrack>(predicate: #Predicate { ids.contains($0.id) }))
                    .map { ($0.id, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            var changes = SyncSummary.Changes()
            for song in songs {
                if let row = rows[song.id] {
                    if row.apply(song, lookups: lookups) { changes.updated += 1 }
                } else {
                    let row = LibraryTrack(id: song.id)
                    row.apply(song, lookups: lookups)
                    context.insert(row)
                    changes.added += 1
                }
            }
            try context.save()
            return changes
        }
    }

    private func replaceGenres(_ genres: [Genre]) throws {
        let context = makeContext()
        var rows = Dictionary(
            try context.fetch(FetchDescriptor<LibraryGenre>()).map { ($0.name, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for genre in genres where !genre.name.isEmpty {
            if let row = rows.removeValue(forKey: genre.name) {
                row.apply(genre)
            } else {
                let row = LibraryGenre(name: genre.name)
                row.apply(genre)
                context.insert(row)
            }
        }
        for stale in rows.values {
            context.delete(stale)
        }
        try context.save()
    }

    /// Löscht alle Datensätze, deren ID nicht in `seen` vorkommt. Liefert die Anzahl.
    ///
    /// Voraussetzung: Alle IDs aus `seen` sind bereits gespeichert. Dann genügt meist ein Zählvergleich;
    /// nur wenn wirklich etwas übrig ist, wird die Tabelle seitenweise durchgesehen.
    private func removeStale<Model: PersistentModel>(
        _ type: Model.Type,
        id: KeyPath<Model, String> & Sendable,
        keeping seen: Set<String>
    ) throws -> Int {
        let total = try makeContext().fetchCount(FetchDescriptor<Model>())
        guard total > seen.count else { return 0 }

        let batchSize = 2_000
        var stale: [PersistentIdentifier] = []
        var offset = 0
        while offset < total {
            try autoreleasepool {
                let context = makeContext()
                var descriptor = FetchDescriptor<Model>(sortBy: [SortDescriptor(id)])
                descriptor.propertiesToFetch = [id]
                descriptor.fetchOffset = offset
                descriptor.fetchLimit = batchSize
                for row in try context.fetch(descriptor) where !seen.contains(row[keyPath: id]) {
                    stale.append(row.persistentModelID)
                }
            }
            offset += batchSize
        }

        for chunk in stale.chunked(into: 500) {
            try autoreleasepool {
                let context = makeContext()
                for identifier in chunk {
                    if let row = context.model(for: identifier) as? Model {
                        context.delete(row)
                    }
                }
                try context.save()
            }
        }
        return stale.count
    }

    // MARK: - Wiedergabelisten

    private func syncPlaylists(client: SubsonicClient, progress: SyncProgressHandler?) async throws -> SyncSummary.Changes {
        progress?(SyncProgress(phase: .playlists))
        // Ändert die App währenddessen selbst eine Liste, ist deren Stand neuer als alles, was hier geladen wird.
        let editsAtStart = playlistEditCount
        let remote = try await client.playlists()
        let known = try playlistVersions()
        var changes = SyncSummary.Changes()

        for (index, playlist) in remote.enumerated() {
            try Task.checkCancellation()
            let version = known[playlist.id]
            // Intelligente Wiedergabelisten können sich ändern, ohne dass ihr Änderungsdatum es zeigt.
            let isUnchanged = version != nil
                && !playlist.isReadOnly
                && playlist.changed != nil
                && version?.changed == playlist.changed
                && version?.songCount == playlist.songCount
            if !isUnchanged, !wasPlaylistEdited(playlist.id, since: editsAtStart) {
                let detail = try await client.playlist(id: playlist.id)
                if !wasPlaylistEdited(playlist.id, since: editsAtStart) {
                    changes += try upsertPlaylist(detail)
                }
            }
            progress?(SyncProgress(phase: .playlists, completed: index + 1, total: remote.count))
        }

        // Eine eben erst angelegte Liste fehlt in der vorhin geladenen Übersicht noch.
        let editedMeanwhile = playlistEdits.filter { $0.value > editsAtStart }.keys
        changes.removed = try removeStale(
            LibraryPlaylist.self, id: \.id, keeping: Set(remote.map(\.id)).union(editedMeanwhile)
        )
        return changes
    }

    func notePlaylistEdit(_ id: String) {
        playlistEditCount += 1
        playlistEdits[id] = playlistEditCount
    }

    private func wasPlaylistEdited(_ id: String, since count: Int) -> Bool {
        (playlistEdits[id] ?? 0) > count
    }

    private struct PlaylistVersion {
        var changed: Date?
        var songCount: Int
    }

    private func playlistVersions() throws -> [String: PlaylistVersion] {
        let context = makeContext()
        return Dictionary(
            try context.fetch(FetchDescriptor<LibraryPlaylist>()).map {
                ($0.id, PlaylistVersion(changed: $0.changed, songCount: $0.songCount))
            },
            uniquingKeysWith: { first, _ in first }
        )
    }

    private func upsertPlaylist(_ detail: PlaylistDetail) throws -> SyncSummary.Changes {
        let context = makeContext()
        let id = detail.playlist.id
        var changes = SyncSummary.Changes()
        if let row = try context.fetch(FetchDescriptor<LibraryPlaylist>(predicate: #Predicate { $0.id == id })).first {
            if row.apply(detail) { changes.updated = 1 }
        } else {
            let row = LibraryPlaylist(id: id)
            row.apply(detail)
            context.insert(row)
            changes.added = 1
        }
        try context.save()
        return changes
    }

    // MARK: - Favoriten

    /// Setzt und entfernt Favoriten-Markierungen anhand von `getStarred2`. Liefert die Zahl der Änderungen.
    private func applyFavorites(_ starred: SearchResult) throws -> Int {
        let context = makeContext()
        var changed = 0
        var dirty = false

        let tracks = Dictionary(starred.songs.map { ($0.id, $0.starred) }, uniquingKeysWith: { first, _ in first })
        let trackIDs = Array(tracks.keys)
        for row in try context.fetch(FetchDescriptor<LibraryTrack>(
            predicate: #Predicate { $0.starred != nil || trackIDs.contains($0.id) }
        )) {
            let value = tracks[row.id] ?? nil
            if row.starred != value {
                // Nur ein anderes Datum (lokal gesetzt, vom Server genauer gemeldet) zählt nicht als Änderung.
                if (row.starred == nil) != (value == nil) { changed += 1 }
                row.starred = value
                dirty = true
            }
        }

        let albums = Dictionary(starred.albums.map { ($0.id, $0.starred) }, uniquingKeysWith: { first, _ in first })
        let albumIDs = Array(albums.keys)
        for row in try context.fetch(FetchDescriptor<LibraryAlbum>(
            predicate: #Predicate { $0.starred != nil || albumIDs.contains($0.id) }
        )) {
            let value = albums[row.id] ?? nil
            if row.starred != value {
                // Nur ein anderes Datum (lokal gesetzt, vom Server genauer gemeldet) zählt nicht als Änderung.
                if (row.starred == nil) != (value == nil) { changed += 1 }
                row.starred = value
                dirty = true
            }
        }

        let artists = Dictionary(starred.artists.map { ($0.id, $0.starred) }, uniquingKeysWith: { first, _ in first })
        let artistIDs = Array(artists.keys)
        for row in try context.fetch(FetchDescriptor<LibraryArtist>(
            predicate: #Predicate { $0.starred != nil || artistIDs.contains($0.id) }
        )) {
            let value = artists[row.id] ?? nil
            if row.starred != value {
                // Nur ein anderes Datum (lokal gesetzt, vom Server genauer gemeldet) zählt nicht als Änderung.
                if (row.starred == nil) != (value == nil) { changed += 1 }
                row.starred = value
                dirty = true
            }
        }

        if dirty {
            try context.save()
        }
        return changed
    }

    // MARK: - Zustand

    private struct KnownState {
        var lastScan: Date?
        var lastFullSync: Date?
    }

    private func readState() throws -> KnownState {
        let context = makeContext()
        guard let state = try context.fetch(FetchDescriptor<LibraryState>()).first else { return KnownState() }
        return KnownState(lastScan: state.lastScan, lastFullSync: state.lastFullSync)
    }

    private func updateState(_ change: (LibraryState) -> Void) throws {
        let context = makeContext()
        let state: LibraryState
        if let existing = try context.fetch(FetchDescriptor<LibraryState>()).first {
            state = existing
        } else {
            state = LibraryState()
            context.insert(state)
        }
        change(state)
        try context.save()
    }

    private func makeContext() -> ModelContext {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        return context
    }
}

extension Array {
    func chunked(into size: Int) -> [[Element]] {
        guard size > 0 else { return [self] }
        return stride(from: 0, to: count, by: size).map { Array(self[$0..<Swift.min($0 + size, count)]) }
    }
}
