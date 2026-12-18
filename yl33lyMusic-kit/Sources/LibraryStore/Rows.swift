import Foundation
import SwiftData

public struct TrackRow: Sendable, Identifiable, Hashable {
    public let id: String

    public var title: String
    public var sortTitle: String
    public var artist: String
    public var artistSort: String
    public var artistCredits: [ArtistCredit]
    public var album: String
    public var albumSort: String
    public var albumID: String?
    public var albumArtist: String
    public var albumArtistSort: String
    public var albumArtistID: String?

    public var genre: String
    public var genresJoined: String
    public var year: Int
    public var trackNumber: Int
    public var discNumber: Int
    public var duration: Int
    public var size: Int
    public var suffix: String
    public var bitRate: Int

    public var rating: Int
    public var isStarred: Bool
    public var dateStarred: Date?
    public var playCount: Int
    public var dateAdded: Date?
    public var lastPlayed: Date?

    public var coverArt: String?
    public var isCompilation: Bool
    public var searchText: String
    public var path: String?
    public var isrc: String

    public var trackGain: Double?
    public var albumGain: Double?
    public var trackPeak: Double?
    public var albumPeak: Double?

    public var albumArtistKey: String { ArtistKey.make(id: albumArtistID, sortName: albumArtistSort) }

    public init(_ track: LibraryTrack) {
        id = track.id
        title = track.title
        sortTitle = track.sortTitle
        artist = track.artistName
        artistSort = track.artistSortName
        let credits = CreditList.split(track.artistCredits)
        artistCredits = credits.isEmpty
            ? ArtistCredit.single(id: track.artistID, name: track.artistName, sortName: track.artistSortName)
            : credits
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
        dateStarred = track.starred
        playCount = track.playCount
        dateAdded = track.dateAdded
        lastPlayed = track.lastPlayed
        coverArt = track.coverArt
        isCompilation = track.isCompilation
        searchText = track.searchText
        path = track.path
        isrc = track.isrc
        trackGain = track.trackGain
        albumGain = track.albumGain
        trackPeak = track.trackPeak
        albumPeak = track.albumPeak
    }
}

extension TrackRow {
    public init(
        id: String, title: String, artist: String, artistCredits: [ArtistCredit]? = nil,
        album: String, albumID: String?, albumArtist: String, albumArtistID: String?, genre: String = "", year: Int = 0,
        trackNumber: Int = 0, discNumber: Int = 1, duration: Int = 0, size: Int = 0,
        suffix: String = "", bitRate: Int = 0, rating: Int = 0, isStarred: Bool = false,
        playCount: Int = 0, dateAdded: Date? = nil, lastPlayed: Date? = nil, coverArt: String? = nil,
        trackGain: Double? = nil, albumGain: Double? = nil, trackPeak: Double? = nil, albumPeak: Double? = nil,
        path: String? = nil, isrc: String = ""
    ) {
        self.id = id
        self.title = title
        sortTitle = SortKey.make(title)
        self.artist = artist
        artistSort = SortKey.make(artist)
        self.artistCredits = artistCredits ?? ArtistCredit.single(
            id: artist == albumArtist ? albumArtistID : nil, name: artist, sortName: artistSort
        )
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
        searchText = SortKey.searchText([title, artist, album, albumArtist] + self.artistCredits.map(\.name))
        self.path = path
        self.isrc = isrc
        self.trackGain = trackGain
        self.albumGain = albumGain
        self.trackPeak = trackPeak
        self.albumPeak = albumPeak
    }
}

extension AlbumRow {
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

public struct AlbumRow: Sendable, Identifiable, Hashable {
    public let id: String

    public var name: String
    public var sortName: String
    public var artist: String
    public var artistSort: String
    public var artistID: String?
    public var coverArt: String?
    public var songCount: Int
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

public enum ArtistKey {
    static let namePrefix = "name:"

    static func make(id: String?, sortName: String) -> String {
        id ?? namePrefix + sortName
    }

    public static func serverID(_ key: String) -> String? {
        key.isEmpty || key.hasPrefix(namePrefix) ? nil : key
    }
}

public struct ArtistCovers: Sendable, Hashable {
    private var known: [String: String?]

    public init(_ known: [String: String?] = [:]) {
        self.known = known
    }

    public func coverArt(artistKey: String) -> String? {
        guard !artistKey.isEmpty, !artistKey.hasPrefix(ArtistKey.namePrefix) else { return nil }
        if let cover = known[artistKey] { return cover }
        return "ar-" + artistKey
    }
}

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

    func artistCovers() throws -> ArtistCovers {
        var descriptor = FetchDescriptor<LibraryArtist>()
        descriptor.propertiesToFetch = [\.id, \.coverArt]
        let artists = try makeContext().fetch(descriptor)
        return ArtistCovers(Dictionary(artists.map { ($0.id, $0.coverArt) }, uniquingKeysWith: { first, _ in first }))
    }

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
    public func trackRows() async throws -> [TrackRow] {
        try await reader.trackRows()
    }

    public func albumRows() async throws -> [AlbumRow] {
        try await reader.albumRows()
    }

    @concurrent
    public func artistCovers() async throws -> ArtistCovers {
        try reader.artistCovers()
    }
}

