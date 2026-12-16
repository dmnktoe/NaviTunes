import Foundation

/// One disc of an album with its tracks in order.
public struct AlbumDisc: Sendable, Identifiable, Hashable {
    /// Disc number, at least 1.
    public var number: Int
    public var tracks: [TrackRow]

    public var id: Int { number }

    public init(number: Int, tracks: [TrackRow]) {
        self.number = number
        self.tracks = tracks
    }
}

/// An artist as the album and artist pages name it.
public struct ArtistIdentity: Sendable, Hashable {
    /// Key of the album artist: `AlbumRow.artistKey`, `TrackRow.albumArtistKey`.
    public var key: String
    public var name: String
    /// Sort name; the artist's tracks on other artists' albums carry the same one in `TrackRow.artistSort`.
    public var sortName: String

    public init(key: String, name: String, sortName: String) {
        self.key = key
        self.name = name
        self.sortName = sortName
    }
}

/// An artist's albums, split the way the artist page shows them.
public struct ArtistAlbums: Sendable, Hashable {
    /// Albums under the artist's name that are not compilations, newest first.
    public var own: [AlbumRow]
    /// Compilations under the artist's name and other artists' albums with tracks by the artist, newest first.
    public var appearances: [AlbumRow]

    public init(own: [AlbumRow] = [], appearances: [AlbumRow] = []) {
        self.own = own
        self.appearances = appearances
    }

    public var all: [AlbumRow] { own + appearances }
}

/// Picks what the album and artist pages show from the rows in memory.
public enum Discography {
    /// The tracks of an album by disc, each disc in track order. A missing disc number counts as disc 1.
    public static func discs(albumID: String, in tracks: [TrackRow]) -> [AlbumDisc] {
        let sorted = tracks.filter { $0.albumID == albumID }.sorted(by: albumOrder)
        var discs: [AlbumDisc] = []
        for track in sorted {
            let number = max(track.discNumber, 1)
            if discs.last?.number == number {
                discs[discs.count - 1].tracks.append(track)
            } else {
                discs.append(AlbumDisc(number: number, tracks: [track]))
            }
        }
        return discs
    }

    /// Albums newest first; within a year by name.
    public static func newestFirst(_ albums: [AlbumRow]) -> [AlbumRow] {
        albums.sorted { ($1.year, $0.sortName, $0.id) < ($0.year, $1.sortName, $1.id) }
    }

    /// The other albums of the same album artist, newest first.
    public static func moreAlbums(like album: AlbumRow, in albums: [AlbumRow]) -> [AlbumRow] {
        let key = album.artistKey
        return newestFirst(albums.filter { $0.artistKey == key && $0.id != album.id })
    }

    /// The artist behind a key: named after their albums, or after their tracks if no album row has the key.
    public static func artist(key: String, albums: [AlbumRow], tracks: [TrackRow]) -> ArtistIdentity? {
        if let album = albums.first(where: { $0.artistKey == key }) {
            return ArtistIdentity(key: key, name: album.artist, sortName: album.artistSort)
        }
        if let track = tracks.first(where: { $0.albumArtistKey == key }) {
            return ArtistIdentity(key: key, name: track.albumArtist, sortName: track.albumArtistSort)
        }
        return nil
    }

    /// A track counts for the artist as album artist, or as track artist on someone else's album.
    public static func isBy(_ artist: ArtistIdentity, _ track: TrackRow) -> Bool {
        track.albumArtistKey == artist.key || (!artist.sortName.isEmpty && track.artistSort == artist.sortName)
    }

    /// The artist's albums and the albums the artist appears on.
    public static func albums(of artist: ArtistIdentity, albums: [AlbumRow], tracks: [TrackRow]) -> ArtistAlbums {
        var guestAlbumIDs = Set<String>()
        if !artist.sortName.isEmpty {
            for track in tracks where track.artistSort == artist.sortName && track.albumArtistKey != artist.key {
                if let albumID = track.albumID { guestAlbumIDs.insert(albumID) }
            }
        }
        var own: [AlbumRow] = []
        var appearances: [AlbumRow] = []
        for album in albums {
            if album.artistKey == artist.key {
                if album.isCompilation {
                    appearances.append(album)
                } else {
                    own.append(album)
                }
            } else if guestAlbumIDs.contains(album.id) {
                appearances.append(album)
            }
        }
        return ArtistAlbums(own: newestFirst(own), appearances: newestFirst(appearances))
    }

    /// Everything by the artist, album by album in the order of `albums`, each album in disc and track order.
    /// From other artists' albums only the artist's own tracks; tracks of unknown albums come last.
    public static func tracks(of artist: ArtistIdentity, albums: [AlbumRow], tracks: [TrackRow]) -> [TrackRow] {
        var position: [String: Int] = [:]
        for (index, album) in albums.enumerated() where position[album.id] == nil {
            position[album.id] = index
        }
        let unknown = albums.count
        return tracks
            .filter { isBy(artist, $0) }
            .map { track in (album: track.albumID.flatMap { position[$0] } ?? unknown, track: track) }
            .sorted { lhs, rhs in
                if lhs.album != rhs.album { return lhs.album < rhs.album }
                return albumOrder(lhs.track, rhs.track)
            }
            .map(\.track)
    }

    /// The artist's most played tracks: most plays first, then the most recently played. Unplayed tracks are left out.
    public static func topTracks(of artist: ArtistIdentity, in tracks: [TrackRow], limit: Int = 10) -> [TrackRow] {
        let played = tracks.filter { $0.playCount > 0 && isBy(artist, $0) }
        let sorted = played.sorted { lhs, rhs in
            if lhs.playCount != rhs.playCount { return lhs.playCount > rhs.playCount }
            let left = lhs.lastPlayed ?? .distantPast
            let right = rhs.lastPlayed ?? .distantPast
            if left != right { return left > right }
            return (lhs.sortTitle, lhs.id) < (rhs.sortTitle, rhs.id)
        }
        return Array(sorted.prefix(max(limit, 0)))
    }

    /// Disc, track number, title: the order of an album.
    private static func albumOrder(_ lhs: TrackRow, _ rhs: TrackRow) -> Bool {
        (lhs.discNumber, lhs.trackNumber, lhs.sortTitle, lhs.id) < (rhs.discNumber, rhs.trackNumber, rhs.sortTitle, rhs.id)
    }
}
