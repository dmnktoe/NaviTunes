import Foundation
import LibraryStore
import NavidromeKit
import Observation
import OSLog

/// The library in memory, as the views show it.
///
/// Tracks and albums are read from the mirror once in the background and reloaded after every sync
/// that brought changes. Sorting, filtering and searching then work on these lists and are instant
/// even for large libraries.
@Observable
public final class LibraryContent {
    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Library")

    /// All tracks, in no particular order.
    public private(set) var tracks: [TrackRow] = []
    /// All albums, sorted by artist, year and name (the order of the grid).
    public private(set) var albums: [AlbumRow] = []
    public private(set) var browser = ColumnBrowser(albums: [])
    /// `false` until the library has been read for the first time.
    public private(set) var isLoaded = false
    /// Increments with every change to `tracks`; views then recompute.
    public private(set) var revision = 0
    public private(set) var totalDuration = 0
    public private(set) var totalSize = 0
    /// Message when a rating or favorite could not be saved.
    public var editError: String?
    /// Message when the mirror could not be read. The next sync tries again.
    public private(set) var loadError: String?

    private let library: Library
    private let client: SubsonicClient
    private var positions: [String: Int] = [:]
    private var generation = 0

    /// Changes the server hasn't confirmed yet. They keep applying after a reload until they're through,
    /// so the display doesn't briefly jump back to the old state.
    private struct Overlay {
        var ids: [String]
        var apply: (inout TrackRow) -> Void
    }
    @ObservationIgnored private var overlays: [Int: Overlay] = [:]
    @ObservationIgnored private var overlaySerial = 0
    /// Changes go to the server one after another, in the order they were made.
    @ObservationIgnored private var tail: Task<Void, Never>?

    public init(library: Library, client: SubsonicClient) {
        self.library = library
        self.client = client
    }

    // MARK: - Loading

    /// Rereads the library from the mirror. If a later call overtakes this one, the later one wins.
    public func reload() async {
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
            Self.log.info("Library read: \(loaded.tracks.count) tracks, \(loaded.albums.count) albums in \(milliseconds) ms")
        } catch is CancellationError {
            // Signed out: nothing to do.
        } catch {
            // SwiftData errors can carry the store's path, which names the server and user.
            Self.log.error("Reading the library failed: \(String(describing: error), privacy: .private)")
            guard current == generation else { return }
            loadError = String(localized: "The library on this device couldn’t be read. \(error.localizedDescription)")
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

    /// Generated library for testing large amounts: 10 tracks per album, 10 albums per artist.
    @concurrent
    private nonisolated static func demo(trackCount: Int) async -> Loaded {
        let genres = ["Rock", "Pop", "Jazz", "Electronic", "Classical", "Hip-Hop", "Metal", "Folk", "Soul", "Ambient"]
        let words = ["Amber", "Blue", "Chrome", "Dusk", "Echo", "Far", "Glass", "Harbor", "Island", "Jade", "Kite", "Light",
                     "Moon", "Mist", "Ocean", "Path", "Quarry", "Rain", "Star", "Tide", "Union", "Wind", "Zenith"]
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

    // MARK: - Lookup

    public func row(for id: String) -> TrackRow? {
        positions[id].map { tracks[$0] }
    }

    /// The rows for the IDs, in the order of `ids`; unknown IDs are left out.
    public func rows(for ids: some Sequence<String>) -> [TrackRow] {
        ids.compactMap { id in positions[id].map { tracks[$0] } }
    }

    // MARK: - Editing

    /// Rates tracks with 0 to 5 stars. The display changes immediately; if the server refuses, the old state applies again.
    /// - Parameter undoManager: registers “Undo Rating”, which gives every track its previous rating back.
    public func setRating(_ rating: Int, for ids: [String], undoManager: UndoManager? = nil) {
        let rating = min(max(rating, 0), 5)
        if let undoManager, !ids.isEmpty {
            let previous = Dictionary(grouping: ids) { row(for: $0)?.rating ?? 0 }
            undoManager.registerEdit(on: self, named: String(localized: "Rating")) { content, manager in
                for (value, group) in previous {
                    content.setRating(value, for: group, undoManager: manager)
                }
            }
        }
        change(ids, { $0.rating = rating }, failure: String(localized: "The rating couldn’t be saved.")) { library, client in
            try await library.setRating(rating, trackIDs: ids, using: client)
        }
    }

    /// Marks tracks as favorites or removes the mark.
    /// - Parameter undoManager: registers “Undo Favorite”, which gives every track its previous mark back.
    public func setStarred(_ starred: Bool, for ids: [String], undoManager: UndoManager? = nil) {
        if let undoManager, !ids.isEmpty {
            let previous = Dictionary(grouping: ids) { row(for: $0)?.isStarred ?? false }
            undoManager.registerEdit(on: self, named: String(localized: "Favorite")) { content, manager in
                for (value, group) in previous {
                    content.setStarred(value, for: group, undoManager: manager)
                }
            }
        }
        change(ids, { $0.isStarred = starred }, failure: String(localized: "The favorite couldn’t be saved.")) { library, client in
            try await library.setStarred(starred, trackIDs: ids, using: client)
        }
    }

    /// Counts a play in the display. `Playback` has already informed the server and the mirror.
    public func recordPlay(trackID: String, at date: Date) {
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
                // Demo data doesn't exist on any server.
                try await send(library, AppProfile.demoTrackCount == nil ? client : nil)
                // The mirror now has the same state; a later reload no longer needs the overlay.
                overlays[key] = nil
            } catch {
                Self.log.error("Edit failed: \(String(describing: error), privacy: .public)")
                overlays[key] = nil
                // The mirror contains exactly what the server accepted; changes still pending stay visible.
                await reload()
                editError = failure + " " + error.localizedDescription
            }
        }
    }
}
