import Foundation

/// Welche Titel die Liste zeigt: Auswahl im Spaltenbrowser plus Suchtext.
public struct TrackFilter: Sendable, Hashable {
    /// Suchtext. Mehrere Wörter müssen alle vorkommen, in beliebiger Reihenfolge und beliebigem Feld.
    public var search: String
    public var genre: String?
    /// Schlüssel des Albuminterpreten (`TrackRow.albumArtistKey`).
    public var artistKey: String?
    public var albumID: String?

    public init(search: String = "", genre: String? = nil, artistKey: String? = nil, albumID: String? = nil) {
        self.search = search
        self.genre = genre
        self.artistKey = artistKey
        self.albumID = albumID
    }

    public var isEmpty: Bool {
        genre == nil && artistKey == nil && albumID == nil && Self.words(in: search).isEmpty
    }

    /// Die passenden Zeilen, in der Reihenfolge von `rows`.
    public func apply(to rows: [TrackRow]) -> [TrackRow] {
        let words = Self.words(in: search)
        let genreNeedle = genre.map(GenreList.needle)
        if words.isEmpty, genreNeedle == nil, artistKey == nil, albumID == nil {
            return rows
        }
        return rows.filter { row in
            if let albumID, row.albumID != albumID { return false }
            if let artistKey, row.albumArtistKey != artistKey { return false }
            if let genreNeedle, !row.genresJoined.contains(genreNeedle) { return false }
            for word in words where !row.searchText.contains(word) { return false }
            return true
        }
    }

    /// Wie `apply`, für Alben. Genre und Interpret zählen, der Suchtext durchsucht Albumname und Interpret.
    public func apply(to albums: [AlbumRow]) -> [AlbumRow] {
        let words = Self.words(in: search)
        if words.isEmpty, genre == nil, artistKey == nil, albumID == nil {
            return albums
        }
        return albums.filter { album in
            if let albumID, album.id != albumID { return false }
            if let artistKey, album.artistKey != artistKey { return false }
            if let genre, !album.genres.contains(genre) { return false }
            for word in words where !album.searchText.contains(word) { return false }
            return true
        }
    }

    /// Suchwörter in derselben Form wie `searchText`: klein, ohne Akzente.
    static func words(in search: String) -> [String] {
        SortKey.fold(search).split(whereSeparator: \.isWhitespace).map(String.init)
    }
}

/// Die drei Spalten des Browsers: Genre, Interpret, Album. Jede Spalte hängt von der Auswahl links davon ab.
public struct ColumnBrowser: Sendable {
    public struct Artist: Sendable, Identifiable, Hashable {
        /// Schlüssel für `TrackFilter.artistKey`.
        public let id: String
        public let name: String
        public let sortName: String
    }

    private let albums: [AlbumRow]
    public let genres: [String]

    public init(albums: [AlbumRow]) {
        self.albums = albums.sorted { ($0.sortName, $0.year, $0.id) < ($1.sortName, $1.year, $1.id) }
        genres = Set(albums.flatMap(\.genres))
            .map { (SortKey.fold($0), $0) }
            .sorted { $0 < $1 }
            .map(\.1)
    }

    /// Albuminterpreten, die mindestens ein Album im Genre haben (alle, wenn `genre` fehlt).
    public func artists(genre: String?) -> [Artist] {
        var seen = Set<String>()
        var result: [Artist] = []
        for album in albums where genre == nil || album.genres.contains(genre!) {
            if seen.insert(album.artistKey).inserted {
                result.append(Artist(id: album.artistKey, name: album.artist, sortName: album.artistSort))
            }
        }
        return result.sorted { ($0.sortName, $0.id) < ($1.sortName, $1.id) }
    }

    /// Alben, alphabetisch, eingeschränkt auf Genre und Interpret.
    public func albums(genre: String?, artistKey: String?) -> [AlbumRow] {
        albums.filter { album in
            (genre == nil || album.genres.contains(genre!)) && (artistKey == nil || album.artistKey == artistKey)
        }
    }
}
