import Foundation
import SwiftData

// The UI does not work with the database objects but with plain values: the whole library is
// read once in the background into `TrackRow` and `AlbumRow` lists. Sorting, filtering and
// searching then run in memory and are instant even with 50,000 tracks. (Loading all tracks
// as database objects, by contrast, takes over a second and several hundred MB.)

/// A row of the track list.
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
    /// All genres, enclosed in separators (see `LibraryTrack.genresJoined`).
    public var genresJoined: String
    public var year: Int
    public var trackNumber: Int
    public var discNumber: Int
    /// Seconds
    public var duration: Int
    /// Bytes
    public var size: Int
    public var suffix: String
    /// kbit/s
    public var bitRate: Int

    /// 0 to 5 stars
    public var rating: Int
    public var isStarred: Bool
    public var playCount: Int
    public var dateAdded: Date?
    public var lastPlayed: Date?

    public var coverArt: String?
    public var isCompilation: Bool
    public var searchText: String
    /// Location of the file below the server's music folder, as Navidrome reports it.
    public var path: String?

    /// ReplayGain: gain in decibels and peak level (1 = full scale), if the file provides them.
    public var trackGain: Double?
    public var albumGain: Double?
    public var trackPeak: Double?
    public var albumPeak: Double?

    /// Key of the album artist for the column browser: the ID, or the name as a fallback.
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
        path = track.path
        trackGain = track.trackGain
        albumGain = track.albumGain
        trackPeak = track.trackPeak
        albumPeak = track.albumPeak
    }
}

extension TrackRow {
    /// Row built from individual values, for demo data and tests. Sort keys and search text are built as during a sync.
    public init(
        id: String, title: String, artist: String, album: String, albumID: String?,
        albumArtist: String, albumArtistID: String?, genre: String = "", year: Int = 0,
        trackNumber: Int = 0, discNumber: Int = 1, duration: Int = 0, size: Int = 0,
        suffix: String = "", bitRate: Int = 0, rating: Int = 0, isStarred: Bool = false,
        playCount: Int = 0, dateAdded: Date? = nil, lastPlayed: Date? = nil, coverArt: String? = nil,
        trackGain: Double? = nil, albumGain: Double? = nil, trackPeak: Double? = nil, albumPeak: Double? = nil,
        path: String? = nil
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
        self.path = path
        self.trackGain = trackGain
        self.albumGain = albumGain
        self.trackPeak = trackPeak
        self.albumPeak = albumPeak
    }
}

extension AlbumRow {
    /// Album built from individual values, for demo data and tests.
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

/// An album for the grid and the column browser.
public struct AlbumRow: Sendable, Identifiable, Hashable {
    public let id: String

    public var name: String
    public var sortName: String
    public var artist: String
    public var artistSort: String
    public var artistID: String?
    public var coverArt: String?
    public var songCount: Int
    /// Seconds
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

/// Reads the library into plain values in the background.
///
/// Reading happens in batches to keep memory use small. Paging goes by ID (unique and indexed)
/// instead of by offset: that way every batch costs the same, and if the sync writes in the
/// meantime, no row appears twice. The sort order must be bytewise, like the comparison
/// `id > last`; the usual locale-aware order ("t10" after "t9") would skip rows.
///
/// Large tables are split into several ID ranges that are read concurrently.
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

    /// Upper bounds of the ID ranges; the last range is open-ended (`nil`).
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
    /// All tracks as plain values, in no particular order. Runs in the background.
    public func trackRows() async throws -> [TrackRow] {
        try await reader.trackRows()
    }

    /// All albums as plain values, in no particular order. Runs in the background.
    public func albumRows() async throws -> [AlbumRow] {
        try await reader.albumRows()
    }
}
