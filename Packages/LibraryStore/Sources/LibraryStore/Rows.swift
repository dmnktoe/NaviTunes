import Foundation
import SwiftData

// Die Oberfläche arbeitet nicht mit den Datenbank-Objekten, sondern mit einfachen Werten:
// Die ganze Mediathek wird einmal im Hintergrund in `TrackRow`- und `AlbumRow`-Listen gelesen.
// Sortieren, Filtern und Suchen laufen danach im Arbeitsspeicher und sind auch bei
// 50.000 Titeln sofort da. (Alle Titel als Datenbank-Objekte zu laden kostet dagegen
// über eine Sekunde und mehrere hundert MB.)

/// Eine Zeile der Titelliste.
public struct TrackRow: Sendable, Identifiable, Hashable {
    public let id: String

    public var title: String
    public var sortTitle: String
    public var artist: String
    public var artistSort: String
    public var album: String
    public var albumSort: String
    public var albumID: String?
    public var albumArtist: String
    public var albumArtistSort: String
    public var albumArtistID: String?

    public var genre: String
    /// Alle Genres, mit Trennzeichen umschlossen (siehe `LibraryTrack.genresJoined`).
    public var genresJoined: String
    public var year: Int
    public var trackNumber: Int
    public var discNumber: Int
    /// Sekunden
    public var duration: Int
    /// Bytes
    public var size: Int
    public var suffix: String
    /// kbit/s
    public var bitRate: Int

    /// 0 bis 5 Sterne
    public var rating: Int
    public var isStarred: Bool
    public var playCount: Int
    public var dateAdded: Date?
    public var lastPlayed: Date?

    public var coverArt: String?
    public var isCompilation: Bool
    public var searchText: String

    /// ReplayGain: Verstärkung in Dezibel und Spitzenpegel (1 = Vollaussteuerung), soweit die Datei sie nennt.
    public var trackGain: Double?
    public var albumGain: Double?
    public var trackPeak: Double?
    public var albumPeak: Double?

    /// Schlüssel des Albuminterpreten für den Spaltenbrowser: die ID, ersatzweise der Name.
    public var albumArtistKey: String { ArtistKey.make(id: albumArtistID, sortName: albumArtistSort) }

    public init(_ track: LibraryTrack) {
        id = track.id
        title = track.title
        sortTitle = track.sortTitle
        artist = track.artistName
        artistSort = track.artistSortName
        album = track.albumName
        albumSort = track.albumSortName
        albumID = track.albumID
        albumArtist = track.albumArtistName
        albumArtistSort = track.albumArtistSortName
        albumArtistID = track.albumArtistID
        genre = track.genre
        genresJoined = track.genresJoined
        year = track.year
        trackNumber = track.trackNumber
        discNumber = track.discNumber
        duration = track.duration
        size = track.size
        suffix = track.suffix
        bitRate = track.bitRate
        rating = track.rating
        isStarred = track.starred != nil
        playCount = track.playCount
        dateAdded = track.dateAdded
        lastPlayed = track.lastPlayed
        coverArt = track.coverArt
        isCompilation = track.isCompilation
        searchText = track.searchText
        trackGain = track.trackGain
        albumGain = track.albumGain
        trackPeak = track.trackPeak
        albumPeak = track.albumPeak
    }
}

extension TrackRow {
    /// Zeile aus einzelnen Angaben, für Vorführdaten und Tests. Sortierschlüssel und Suchtext entstehen wie beim Abgleich.
    public init(
        id: String, title: String, artist: String, album: String, albumID: String?,
        albumArtist: String, albumArtistID: String?, genre: String = "", year: Int = 0,
        trackNumber: Int = 0, discNumber: Int = 1, duration: Int = 0, size: Int = 0,
        suffix: String = "", bitRate: Int = 0, rating: Int = 0, isStarred: Bool = false,
        playCount: Int = 0, dateAdded: Date? = nil, lastPlayed: Date? = nil, coverArt: String? = nil,
        trackGain: Double? = nil, albumGain: Double? = nil, trackPeak: Double? = nil, albumPeak: Double? = nil
    ) {
        self.id = id
        self.title = title
        sortTitle = SortKey.make(title)
        self.artist = artist
        artistSort = SortKey.make(artist)
        self.album = album
        albumSort = SortKey.make(album)
        self.albumID = albumID
        self.albumArtist = albumArtist
        albumArtistSort = SortKey.make(albumArtist)
        self.albumArtistID = albumArtistID
        self.genre = genre
        genresJoined = GenreList.join(genre.isEmpty ? [] : [genre])
        self.year = year
        self.trackNumber = trackNumber
        self.discNumber = discNumber
        self.duration = duration
        self.size = size
        self.suffix = suffix
        self.bitRate = bitRate
        self.rating = rating
        self.isStarred = isStarred
        self.playCount = playCount
        self.dateAdded = dateAdded
        self.lastPlayed = lastPlayed
        self.coverArt = coverArt
        isCompilation = false
        searchText = SortKey.searchText([title, artist, album, albumArtist])
        self.trackGain = trackGain
        self.albumGain = albumGain
        self.trackPeak = trackPeak
        self.albumPeak = albumPeak
    }
}

extension AlbumRow {
    /// Album aus einzelnen Angaben, für Vorführdaten und Tests.
    public init(
        id: String, name: String, artist: String, artistID: String?, coverArt: String? = nil,
        songCount: Int = 0, duration: Int = 0, year: Int = 0, genres: [String] = []
    ) {
        self.id = id
        self.name = name
        sortName = SortKey.make(name)
        self.artist = artist
        artistSort = SortKey.make(artist)
        self.artistID = artistID
        self.coverArt = coverArt
        self.songCount = songCount
        self.duration = duration
        self.year = year
        self.genres = genres
        isCompilation = false
        isStarred = false
        dateAdded = nil
        searchText = SortKey.searchText([name, artist])
    }
}

/// Ein Album für Raster und Spaltenbrowser.
public struct AlbumRow: Sendable, Identifiable, Hashable {
    public let id: String

    public var name: String
    public var sortName: String
    public var artist: String
    public var artistSort: String
    public var artistID: String?
    public var coverArt: String?
    public var songCount: Int
    /// Sekunden
    public var duration: Int
    public var year: Int
    public var genres: [String]
    public var isCompilation: Bool
    public var isStarred: Bool
    public var dateAdded: Date?
    public var searchText: String

    public var artistKey: String { ArtistKey.make(id: artistID, sortName: artistSort) }

    public init(_ album: LibraryAlbum) {
        id = album.id
        name = album.name
        sortName = album.sortName
        artist = album.artistName
        artistSort = album.artistSortName
        artistID = album.artistID
        coverArt = album.coverArt
        songCount = album.songCount
        duration = album.duration
        year = album.year
        genres = album.genres
        isCompilation = album.isCompilation
        isStarred = album.starred != nil
        dateAdded = album.dateAdded
        searchText = album.searchText
    }
}

enum ArtistKey {
    static func make(id: String?, sortName: String) -> String {
        id ?? "name:" + sortName
    }
}

/// Liest die Mediathek im Hintergrund in einfache Werte.
///
/// Gelesen wird portionsweise, damit der Speicherbedarf klein bleibt. Weitergeblättert wird über die
/// ID (eindeutig und indiziert) statt über einen Versatz: So kostet jede Portion gleich viel, und
/// schreibt der Abgleich währenddessen, kommt trotzdem keine Zeile doppelt. Die Sortierung muss
/// dabei byteweise sein wie der Vergleich `id > last`; die übliche sprachabhängige Sortierung
/// ("t10" nach "t9") würde Zeilen überspringen.
///
/// Große Tabellen werden in mehrere ID-Bereiche geteilt, die gleichzeitig gelesen werden.
struct LibraryReader: Sendable {
    let container: ModelContainer
    let batchSize: Int
    let maxPartitions: Int

    init(container: ModelContainer, batchSize: Int = 5_000, maxPartitions: Int = 6) {
        self.container = container
        self.batchSize = max(1, batchSize)
        self.maxPartitions = max(1, maxPartitions)
    }

    func trackRows() async throws -> [TrackRow] {
        let bounds = try boundaries(
            count: { try $0.fetchCount(FetchDescriptor<LibraryTrack>()) },
            idAt: { context, offset in
                var descriptor = FetchDescriptor<LibraryTrack>(sortBy: [SortDescriptor(\.id, comparator: .lexical)])
                descriptor.fetchOffset = offset
                descriptor.fetchLimit = 1
                return try context.fetch(descriptor).first?.id
            }
        )
        return try await read(bounds, id: \.id) { context, after, upTo, limit in
            var descriptor = FetchDescriptor<LibraryTrack>(
                predicate: upTo.map { upTo in #Predicate { $0.id > after && $0.id <= upTo } } ?? #Predicate { $0.id > after },
                sortBy: [SortDescriptor(\.id, comparator: .lexical)]
            )
            descriptor.fetchLimit = limit
            return try context.fetch(descriptor).map(TrackRow.init)
        }
    }

    func albumRows() async throws -> [AlbumRow] {
        let bounds = try boundaries(
            count: { try $0.fetchCount(FetchDescriptor<LibraryAlbum>()) },
            idAt: { context, offset in
                var descriptor = FetchDescriptor<LibraryAlbum>(sortBy: [SortDescriptor(\.id, comparator: .lexical)])
                descriptor.fetchOffset = offset
                descriptor.fetchLimit = 1
                return try context.fetch(descriptor).first?.id
            }
        )
        return try await read(bounds, id: \.id) { context, after, upTo, limit in
            var descriptor = FetchDescriptor<LibraryAlbum>(
                predicate: upTo.map { upTo in #Predicate { $0.id > after && $0.id <= upTo } } ?? #Predicate { $0.id > after },
                sortBy: [SortDescriptor(\.id, comparator: .lexical)]
            )
            descriptor.fetchLimit = limit
            return try context.fetch(descriptor).map(AlbumRow.init)
        }
    }

    /// Obere Grenzen der ID-Bereiche; der letzte Bereich ist nach oben offen (`nil`).
    private func boundaries(
        count: (ModelContext) throws -> Int,
        idAt: (ModelContext, Int) throws -> String?
    ) throws -> [String?] {
        let context = makeContext()
        let total = try count(context)
        let partitions = min(maxPartitions, total / batchSize)
        guard partitions > 1 else { return [nil] }
        var bounds: [String?] = []
        for index in 1..<partitions {
            if let id = try idAt(context, total * index / partitions - 1), id != bounds.last {
                bounds.append(id)
            }
        }
        return bounds + [nil]
    }

    private func read<Row: Sendable>(
        _ bounds: [String?],
        id: KeyPath<Row, String> & Sendable,
        fetch: @escaping @Sendable (ModelContext, _ after: String, _ upTo: String?, _ limit: Int) throws -> [Row]
    ) async throws -> [Row] {
        let parts = try await withThrowingTaskGroup(of: (Int, [Row]).self) { group in
            var lower = ""
            for (index, upper) in bounds.enumerated() {
                let start = lower
                group.addTask {
                    var result: [Row] = []
                    var last = start
                    while true {
                        try Task.checkCancellation()
                        let batch: [Row] = try autoreleasepool {
                            try fetch(makeContext(), last, upper, batchSize)
                        }
                        result.append(contentsOf: batch)
                        guard batch.count == batchSize, let next = batch.last?[keyPath: id] else { break }
                        last = next
                    }
                    return (index, result)
                }
                lower = upper ?? lower
            }
            var parts = [[Row]](repeating: [], count: bounds.count)
            for try await (index, rows) in group { parts[index] = rows }
            return parts
        }
        return parts.count == 1 ? parts[0] : Array(parts.joined())
    }

    private func makeContext() -> ModelContext {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        return context
    }
}

extension Library {
    /// Alle Titel als einfache Werte, in keiner bestimmten Reihenfolge. Läuft im Hintergrund.
    public func trackRows() async throws -> [TrackRow] {
        try await reader.trackRows()
    }

    /// Alle Alben als einfache Werte, in keiner bestimmten Reihenfolge. Läuft im Hintergrund.
    public func albumRows() async throws -> [AlbumRow] {
        try await reader.albumRows()
    }
}
