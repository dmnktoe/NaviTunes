import Foundation

public struct AlbumDisc: Sendable, Identifiable, Hashable {
    public var number: Int
    public var tracks: [TrackRow]

    public var id: Int { number }

    public init(number: Int, tracks: [TrackRow]) {
        self.number = number
        self.tracks = tracks
    }
}

public struct ArtistIdentity: Sendable, Hashable {
    public var key: String
    public var name: String
    public var sortName: String

    public init(key: String, name: String, sortName: String) {
        self.key = key
        self.name = name
        self.sortName = sortName
    }
}

public struct ArtistAlbums: Sendable, Hashable {
    public var own: [AlbumRow]
    public var appearances: [AlbumRow]

    public init(own: [AlbumRow] = [], appearances: [AlbumRow] = []) {
        self.own = own
        self.appearances = appearances
    }

    public var all: [AlbumRow] { own + appearances }
}

public enum Discography {
    public static let variousArtistsID = "63sqASlAfjbGMuLP4JhnZU"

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

    public static func newestFirst(_ albums: [AlbumRow]) -> [AlbumRow] {
        albums.sorted { ($1.year, $0.sortName, $0.id) < ($0.year, $1.sortName, $1.id) }
    }

    public static func moreAlbums(like album: AlbumRow, in albums: [AlbumRow]) -> [AlbumRow] {
        let key = album.artistKey
        return newestFirst(albums.filter { $0.artistKey == key && $0.id != album.id })
    }

    public static func artist(key: String, albums: [AlbumRow], tracks: [TrackRow]) -> ArtistIdentity? {
        if let album = albums.first(where: { $0.artistKey == key }) {
            return ArtistIdentity(key: key, name: album.artist, sortName: album.artistSort)
        }
        if let track = tracks.first(where: { $0.albumArtistKey == key }) {
            return ArtistIdentity(key: key, name: track.albumArtist, sortName: track.albumArtistSort)
        }
        for track in tracks {
            if let credit = track.artistCredits.first(where: { $0.key == key }) {
                return ArtistIdentity(key: key, name: credit.name, sortName: credit.sortName)
            }
        }
        return nil
    }

    public static func isVariousArtists(key: String, name: String) -> Bool {
        key == variousArtistsID || SortKey.fold(name) == SortKey.fold("Various Artists")
    }

    public static func isCompilationArtist(key: String, name: String, albums: [AlbumRow]) -> Bool {
        if isVariousArtists(key: key, name: name) { return true }
        var hasAlbums = false
        for album in albums where album.artistKey == key {
            guard album.isCompilation else { return false }
            hasAlbums = true
        }
        return hasAlbums
    }

    public static func compilationCovers(of key: String, albums: [AlbumRow], limit: Int = 4) -> [String] {
        var seen = Set<String>()
        var covers: [String] = []
        for album in newestFirst(albums.filter { $0.artistKey == key && $0.isCompilation }) {
            guard let cover = album.coverArt, seen.insert(cover).inserted else { continue }
            covers.append(cover)
            if covers.count == limit { break }
        }
        return covers
    }

    public static func isBy(_ artist: ArtistIdentity, _ track: TrackRow) -> Bool {
        track.involves(artistKey: artist.key) || (!artist.sortName.isEmpty && track.artistSort == artist.sortName)
    }

    public static func albums(of artist: ArtistIdentity, albums: [AlbumRow], tracks: [TrackRow]) -> ArtistAlbums {
        var guestAlbumIDs = Set<String>()
        for track in tracks where track.albumArtistKey != artist.key && isBy(artist, track) {
            if let albumID = track.albumID { guestAlbumIDs.insert(albumID) }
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

    public static func guestTracks(of artist: ArtistIdentity, albums: [AlbumRow], tracks: [TrackRow]) -> [TrackRow] {
        let own = Set(albums.filter { $0.artistKey == artist.key }.map(\.id))
        return Discography.tracks(of: artist, albums: albums, tracks: tracks).filter { track in
            track.albumArtistKey != artist.key && !(track.albumID.map(own.contains) ?? false)
        }
    }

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

    private static func albumOrder(_ lhs: TrackRow, _ rhs: TrackRow) -> Bool {
        (lhs.discNumber, lhs.trackNumber, lhs.sortTitle, lhs.id) < (rhs.discNumber, rhs.trackNumber, rhs.sortTitle, rhs.id)
    }
}

