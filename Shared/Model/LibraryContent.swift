import Foundation
import LibraryStore
import NavidromeKit
import Observation
import OSLog

/// Die Mediathek im Arbeitsspeicher, wie die Ansichten sie zeigen.
///
/// Titel und Alben werden einmal im Hintergrund aus dem Spiegel gelesen und nach jedem Abgleich mit
/// Änderungen neu geladen. Sortieren, Filtern und Suchen arbeiten danach auf diesen Listen und sind
/// auch bei großen Mediatheken sofort da.
@Observable
final class LibraryContent {
    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Mediathek")

    /// Alle Titel, in keiner bestimmten Reihenfolge.
    private(set) var tracks: [TrackRow] = []
    /// Alle Alben, sortiert nach Interpret, Jahr und Name (die Reihenfolge des Rasters).
    private(set) var albums: [AlbumRow] = []
    private(set) var browser = ColumnBrowser(albums: [])
    /// `false`, bis die Mediathek zum ersten Mal gelesen ist.
    private(set) var isLoaded = false
    /// Zählt bei jeder Änderung an `tracks` hoch; Ansichten rechnen dann neu.
    private(set) var revision = 0
    private(set) var totalDuration = 0
    private(set) var totalSize = 0
    /// Meldung, wenn eine Bewertung oder ein Favorit nicht gespeichert werden konnte.
    var editError: String?
    /// Meldung, wenn der Spiegel nicht gelesen werden konnte. Der nächste Abgleich versucht es erneut.
    private(set) var loadError: String?

    private let library: Library
    private let client: SubsonicClient
    private var positions: [String: Int] = [:]
    private var generation = 0

    /// Änderungen, die der Server noch nicht bestätigt hat. Sie gelten auch nach einem Neuladen weiter,
    /// bis sie durch sind, damit die Anzeige nicht kurz auf den alten Stand zurückspringt.
    private struct Overlay {
        var ids: [String]
        var apply: (inout TrackRow) -> Void
    }
    @ObservationIgnored private var overlays: [Int: Overlay] = [:]
    @ObservationIgnored private var overlaySerial = 0
    /// Änderungen gehen der Reihe nach zum Server, in der Reihenfolge, in der sie gemacht wurden.
    @ObservationIgnored private var tail: Task<Void, Never>?

    init(library: Library, client: SubsonicClient) {
        self.library = library
        self.client = client
    }

    // MARK: - Laden

    /// Liest die Mediathek neu aus dem Spiegel. Überholt ein späterer Aufruf diesen, gewinnt der spätere.
    func reload() async {
        generation += 1
        let current = generation
        let clock = ContinuousClock()
        let started = clock.now
        do {
            let loaded: Loaded
            if let count = AppProfile.demoTrackCount {
                loaded = await Self.demo(trackCount: count)
            } else {
                async let tracks = library.trackRows()
                async let albums = library.albumRows()
                loaded = await Self.prepare(tracks: try tracks, albums: try albums)
            }
            guard current == generation else { return }
            var tracks = loaded.tracks
            for key in overlays.keys.sorted() {
                guard let overlay = overlays[key] else { continue }
                for id in overlay.ids {
                    if let position = loaded.positions[id] { overlay.apply(&tracks[position]) }
                }
            }
            self.tracks = tracks
            albums = loaded.albums
            browser = loaded.browser
            positions = loaded.positions
            totalDuration = loaded.totalDuration
            totalSize = loaded.totalSize
            isLoaded = true
            loadError = nil
            revision += 1
            let elapsed = clock.now - started
            let milliseconds = Int(elapsed.components.seconds) * 1000 + Int(elapsed.components.attoseconds / 1_000_000_000_000_000)
            Self.log.info("Mediathek gelesen: \(loaded.tracks.count) Titel, \(loaded.albums.count) Alben in \(milliseconds) ms")
        } catch is CancellationError {
            // Abgemeldet: nichts zu tun.
        } catch {
            Self.log.error("Mediathek lesen fehlgeschlagen: \(String(describing: error), privacy: .public)")
            guard current == generation else { return }
            loadError = "Die Mediathek auf diesem Gerät ließ sich nicht lesen. " + error.localizedDescription
        }
    }

    private struct Loaded: Sendable {
        var tracks: [TrackRow]
        var albums: [AlbumRow]
        var browser: ColumnBrowser
        var positions: [String: Int]
        var totalDuration: Int
        var totalSize: Int
    }

    @concurrent
    private nonisolated static func prepare(tracks: [TrackRow], albums: [AlbumRow]) async -> Loaded {
        var positions: [String: Int] = [:]
        positions.reserveCapacity(tracks.count)
        var duration = 0
        var size = 0
        for (index, track) in tracks.enumerated() {
            positions[track.id] = index
            duration += track.duration
            size += track.size
        }
        let sorted = albums.sorted {
            ($0.artistSort, $0.year, $0.sortName, $0.id) < ($1.artistSort, $1.year, $1.sortName, $1.id)
        }
        return Loaded(
            tracks: tracks, albums: sorted, browser: ColumnBrowser(albums: albums),
            positions: positions, totalDuration: duration, totalSize: size
        )
    }

    /// Erzeugte Mediathek zum Prüfen großer Mengen: 10 Titel je Album, 10 Alben je Interpret.
    @concurrent
    private nonisolated static func demo(trackCount: Int) async -> Loaded {
        let genres = ["Rock", "Pop", "Jazz", "Electronic", "Klassik", "Hip-Hop", "Metal", "Folk", "Soul", "Ambient"]
        let words = ["Abend", "Blau", "Chrom", "Dunst", "Echo", "Fern", "Glas", "Hafen", "Insel", "Jagd", "Kreis", "Licht",
                     "Mond", "Nebel", "Ozean", "Pfad", "Quelle", "Regen", "Stern", "Tal", "Ufer", "Wind", "Zeit"]
        var tracks: [TrackRow] = []
        var albums: [AlbumRow] = []
        tracks.reserveCapacity(trackCount)
        let reference = Date(timeIntervalSince1970: 1_780_000_000)
        var albumIndex = 0
        while tracks.count < trackCount {
            let artistIndex = albumIndex / 10
            let artist = "\(words[artistIndex % words.count]) \(words[(artistIndex / words.count + 7) % words.count]) \(artistIndex)"
            let album = "\(words[(albumIndex * 7) % words.count])\(words[(albumIndex * 3 + 1) % words.count].lowercased()) \(albumIndex % 10 + 1)"
            let genre = genres[(artistIndex + albumIndex % 3) % genres.count]
            let year = 1965 + (artistIndex * 3 + albumIndex) % 60
            let albumID = "demo-al\(albumIndex)"
            let count = min(10, trackCount - tracks.count)
            for number in 1...count {
                let seed = tracks.count
                tracks.append(TrackRow(
                    id: "demo-t\(seed)",
                    title: "\(words[(seed * 5) % words.count]) \(words[(seed / 3 + 2) % words.count].lowercased()) \(number)",
                    artist: artist, album: album, albumID: albumID, albumArtist: artist, albumArtistID: "demo-a\(artistIndex)",
                    genre: genre, year: year, trackNumber: number, duration: 120 + (seed * 37) % 360,
                    size: 20_000_000 + (seed * 7919) % 30_000_000, suffix: seed % 4 == 0 ? "mp3" : "flac",
                    bitRate: seed % 4 == 0 ? 320 : 900 + seed % 300, rating: seed % 11 == 0 ? seed % 5 + 1 : 0,
                    isStarred: seed % 53 == 0, playCount: (seed * 13) % 40,
                    dateAdded: reference.addingTimeInterval(Double(-(seed % 2000)) * 86_400)
                ))
            }
            albums.append(AlbumRow(
                id: albumID, name: album, artist: artist, artistID: "demo-a\(artistIndex)",
                songCount: count, duration: count * 240, year: year, genres: [genre]
            ))
            albumIndex += 1
        }
        return await prepare(tracks: tracks, albums: albums)
    }

    // MARK: - Nachschlagen

    func row(for id: String) -> TrackRow? {
        positions[id].map { tracks[$0] }
    }

    /// Die Zeilen zu den IDs, in der Reihenfolge von `ids`; Unbekanntes fehlt.
    func rows(for ids: some Sequence<String>) -> [TrackRow] {
        ids.compactMap { id in positions[id].map { tracks[$0] } }
    }

    // MARK: - Ändern

    /// Bewertet Titel mit 0 bis 5 Sternen. Die Anzeige ändert sich sofort; lehnt der Server ab, gilt wieder der alte Stand.
    func setRating(_ rating: Int, for ids: [String]) {
        let rating = min(max(rating, 0), 5)
        change(ids, { $0.rating = rating }, failure: "Die Bewertung konnte nicht gespeichert werden.") { library, client in
            try await library.setRating(rating, trackIDs: ids, using: client)
        }
    }

    /// Markiert Titel als Favoriten oder entfernt die Markierung.
    func setStarred(_ starred: Bool, for ids: [String]) {
        change(ids, { $0.isStarred = starred }, failure: "Der Favorit konnte nicht gespeichert werden.") { library, client in
            try await library.setStarred(starred, trackIDs: ids, using: client)
        }
    }

    /// Zählt eine Wiedergabe in der Anzeige mit. Server und Spiegel hat `Playback` da schon versorgt.
    func recordPlay(trackID: String, at date: Date) {
        guard let position = positions[trackID] else { return }
        tracks[position].playCount += 1
        tracks[position].lastPlayed = date
        revision += 1
    }

    private func change(
        _ ids: [String],
        _ apply: @escaping (inout TrackRow) -> Void,
        failure: String,
        send: @escaping (Library, SubsonicClient?) async throws -> Void
    ) {
        guard !ids.isEmpty else { return }
        for id in ids {
            if let position = positions[id] { apply(&tracks[position]) }
        }
        revision += 1
        overlaySerial += 1
        let key = overlaySerial
        overlays[key] = Overlay(ids: ids, apply: apply)

        let (library, client, previous) = (library, client, tail)
        tail = Task {
            await previous?.value
            do {
                // Vorführdaten gibt es auf keinem Server.
                try await send(library, AppProfile.demoTrackCount == nil ? client : nil)
                // Der Spiegel hat jetzt denselben Stand; ein späteres Neuladen braucht die Ebene nicht mehr.
                overlays[key] = nil
            } catch {
                Self.log.error("Ändern fehlgeschlagen: \(String(describing: error), privacy: .public)")
                overlays[key] = nil
                // Der Spiegel enthält genau das, was der Server angenommen hat; noch offene Änderungen bleiben sichtbar.
                await reload()
                editError = failure + " " + error.localizedDescription
            }
        }
    }
}
