import Foundation

public struct TrackFilter: Sendable, Hashable {
    public var search: String
    public var genre: String?
    public var artistKey: String?
    public var albumID: String?
    public var compilationsOnly: Bool

    public init(
        search: String = "", genre: String? = nil, artistKey: String? = nil, albumID: String? = nil, compilationsOnly: Bool = false
    ) {
        self.search = search
        self.genre = genre
        self.artistKey = artistKey
        self.albumID = albumID
        self.compilationsOnly = compilationsOnly
    }

    public var isEmpty: Bool {
        genre == nil && artistKey == nil && albumID == nil && !compilationsOnly && Self.words(in: search).isEmpty
    }

    public func apply(to rows: [TrackRow]) -> [TrackRow] {
        let words = Self.words(in: search)
        let genreNeedle = genre.map(GenreList.needle)
        if words.isEmpty, genreNeedle == nil, artistKey == nil, albumID == nil, !compilationsOnly {
            return rows
        }
        return rows.filter { row in
            if compilationsOnly, !row.isCompilation { return false }
            if let albumID, row.albumID != albumID { return false }
            if let artistKey, !row.involves(artistKey: artistKey) { return false }
            if let genreNeedle, !row.genresJoined.contains(genreNeedle) { return false }
            for word in words where !row.searchText.contains(word) { return false }
            return true
        }
    }

    public func apply(to albums: [AlbumRow]) -> [AlbumRow] {
        let words = Self.words(in: search)
        if words.isEmpty, genre == nil, artistKey == nil, albumID == nil, !compilationsOnly {
            return albums
        }
        return albums.filter { album in
            if compilationsOnly, !album.isCompilation { return false }
            if let albumID, album.id != albumID { return false }
            if let artistKey, album.artistKey != artistKey { return false }
            if let genre, !album.genres.contains(genre) { return false }
            for word in words where !album.searchText.contains(word) { return false }
            return true
        }
    }

    static func words(in search: String) -> [String] {
        SortKey.fold(search).split(whereSeparator: \.isWhitespace).map(String.init)
    }
}

public struct ColumnBrowser: Sendable {
    public struct Artist: Sendable, Identifiable, Hashable {
        public let id: String
        public let name: String
        public let sortName: String
    }

    private let albums: [AlbumRow]
    private let artists: [Artist]
    private let primaryArtists: [Artist]
    private let artistGenres: [String: Set<String>]
    private let appearances: [String: Set<String>]
    private let albumCounts: [String: Int]
    public let genres: [String]

    public init(albums: [AlbumRow], tracks: [TrackRow] = []) {
        self.albums = albums.sorted { ($0.sortName, $0.year, $0.id) < ($1.sortName, $1.year, $1.id) }
        genres = Set(albums.flatMap(\.genres))
            .map { (SortKey.fold($0), $0) }
            .sorted { $0 < $1 }
            .map(\.1)

        var known: [String: Artist] = [:]
        var artistGenres: [String: Set<String>] = [:]
        var appearances: [String: Set<String>] = [:]
        for album in self.albums {
            let key = album.artistKey
            if known[key] == nil {
                known[key] = Artist(id: key, name: album.artist, sortName: album.artistSort)
            }
            artistGenres[key, default: []].formUnion(album.genres)
        }
        var primaryKeys = Set(known.keys)
        for track in tracks {
            // Ordered credits have no explicit guest role. Keep leads on compilations too.
            if let lead = track.artistCredits.first { primaryKeys.insert(lead.key) }
            for credit in track.artistCredits where credit.key != track.albumArtistKey && ArtistKey.serverID(credit.key) != nil {
                if known[credit.key] == nil {
                    known[credit.key] = Artist(id: credit.key, name: credit.name, sortName: credit.sortName)
                }
                artistGenres[credit.key, default: []].formUnion(track.genreList)
                if let albumID = track.albumID {
                    appearances[credit.key, default: []].insert(albumID)
                }
            }
        }
        artists = known.values.sorted { ($0.sortName, $0.id) < ($1.sortName, $1.id) }
        primaryArtists = artists.filter { primaryKeys.contains($0.id) }
        self.artistGenres = artistGenres
        self.appearances = appearances

        var albumCounts: [String: Int] = [:]
        var albumArtists: [String: String] = [:]
        for album in self.albums {
            albumCounts[album.artistKey, default: 0] += 1
            albumArtists[album.id] = album.artistKey
        }
        for (key, albumIDs) in appearances {
            albumCounts[key, default: 0] += albumIDs.count { albumArtists[$0].map { $0 != key } ?? false }
        }
        self.albumCounts = albumCounts
    }

    public func artists(includingFeaturedOnly: Bool) -> [Artist] {
        includingFeaturedOnly ? artists : primaryArtists
    }

    public func artists(genre: String?) -> [Artist] {
        guard let genre else { return artists }
        return artists.filter { artistGenres[$0.id]?.contains(genre) == true }
    }

    public func albumCount(artistKey: String) -> Int {
        albumCounts[artistKey] ?? 0
    }

    public func albums(genre: String?, artistKey: String?) -> [AlbumRow] {
        let appearing = artistKey.flatMap { appearances[$0] } ?? []
        return albums.filter { album in
            (genre == nil || album.genres.contains(genre!))
                && (artistKey == nil || album.artistKey == artistKey || appearing.contains(album.id))
        }
    }
}

