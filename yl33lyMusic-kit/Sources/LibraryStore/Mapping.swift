import Foundation
import NavidromeKit

struct Updater<Root: AnyObject> {
    let object: Root
    private(set) var changed = false

    init(_ object: Root) {
        self.object = object
    }

    mutating func set<Value: Equatable>(_ keyPath: ReferenceWritableKeyPath<Root, Value>, _ value: Value) {
        guard object[keyPath: keyPath] != value else { return }
        object[keyPath: keyPath] = value
        changed = true
    }
}

struct AlbumLookup: Sendable {
    var sortName: String
    var coverArt: String?
    var isCompilation: Bool
    var artistName: String
    var artistID: String?
}

struct SyncLookups: Sendable {
    var articles: [String] = []
    var artistSortNames: [String: String] = [:]
    var albums: [String: AlbumLookup] = [:]

    func artistSortName(id: String?, name: String) -> String {
        if let id, let known = artistSortNames[id] { return known }
        return SortKey.make(name, ignoring: articles)
    }
}

extension LibraryArtist {
    @discardableResult
    func apply(_ artist: Artist, articles: [String]) -> Bool {
        var update = Updater(self)
        update.set(\.name, artist.name)
        update.set(\.sortName, SortKey.make(artist.sortName ?? artist.name, ignoring: articles))
        update.set(\.albumCount, artist.albumCount)
        update.set(\.coverArt, artist.coverArt)
        update.set(\.starred, artist.starred)
        update.set(\.rating, artist.userRating ?? 0)
        update.set(\.searchText, SortKey.searchText([artist.name]))
        return update.changed
    }
}

extension LibraryAlbum {
    @discardableResult
    func apply(_ album: Album, lookups: SyncLookups) -> Bool {
        let artistName = album.artist ?? ""
        var update = Updater(self)
        update.set(\.name, album.name)
        update.set(\.sortName, SortKey.make(album.sortName ?? album.name, ignoring: lookups.articles))
        update.set(\.artistName, artistName)
        update.set(\.artistID, album.artistID)
        update.set(\.artistSortName, lookups.artistSortName(id: album.artistID, name: artistName))
        update.set(\.coverArt, album.coverArt)
        update.set(\.songCount, album.songCount)
        update.set(\.duration, album.duration)
        update.set(\.playCount, album.playCount)
        update.set(\.year, album.year ?? 0)
        update.set(\.genre, album.genres.first ?? "")
        update.set(\.genresJoined, GenreList.join(album.genres))
        update.set(\.dateAdded, album.created)
        update.set(\.lastPlayed, album.played)
        update.set(\.starred, album.starred)
        update.set(\.rating, album.userRating ?? 0)
        update.set(\.isCompilation, album.isCompilation)
        update.set(\.searchText, SortKey.searchText([album.name, artistName]))
        return update.changed
    }
}

extension AlbumLookup {
    init(_ album: Album, articles: [String]) {
        sortName = SortKey.make(album.sortName ?? album.name, ignoring: articles)
        coverArt = album.coverArt
        isCompilation = album.isCompilation
        artistName = album.artist ?? ""
        artistID = album.artistID
    }
}

extension LibraryTrack {
    @discardableResult
    func apply(_ song: Song, lookups: SyncLookups) -> Bool {
        let album = song.albumID.flatMap { lookups.albums[$0] }
        let artistName = song.artist ?? ""
        let albumName = song.album ?? ""
        let albumArtistName = song.albumArtist ?? album?.artistName ?? artistName
        let albumArtistID = song.albumArtists.first?.id ?? album?.artistID
        let credits = Self.credits(of: song, lookups: lookups)

        var update = Updater(self)
        update.set(\.title, song.title)
        update.set(\.sortTitle, SortKey.make(song.sortName ?? song.title, ignoring: lookups.articles))

        update.set(\.artistName, artistName)
        update.set(\.artistID, song.artistID)
        update.set(\.artistSortName, lookups.artistSortName(id: song.artistID, name: artistName))
        update.set(\.artistCredits, CreditList.join(credits))

        update.set(\.albumName, albumName)
        update.set(\.albumID, song.albumID)
        update.set(\.albumSortName, album?.sortName ?? SortKey.make(albumName, ignoring: lookups.articles))

        update.set(\.albumArtistName, albumArtistName)
        update.set(\.albumArtistID, albumArtistID)
        update.set(\.albumArtistSortName, lookups.artistSortName(id: albumArtistID, name: albumArtistName))

        update.set(\.composer, song.composer)
        update.set(\.trackNumber, song.track ?? 0)
        update.set(\.discNumber, song.discNumber ?? 0)
        update.set(\.year, song.year ?? 0)
        update.set(\.genre, song.genres.first ?? "")
        update.set(\.genresJoined, GenreList.join(song.genres))
        update.set(\.coverArt, album?.coverArt ?? song.coverArt)

        update.set(\.duration, song.duration)
        update.set(\.size, Int(song.size ?? 0))
        update.set(\.suffix, song.suffix ?? "")
        update.set(\.contentType, song.contentType)
        update.set(\.bitRate, song.bitRate ?? 0)
        update.set(\.bitDepth, song.bitDepth ?? 0)
        update.set(\.samplingRate, song.samplingRate ?? 0)
        update.set(\.channelCount, song.channelCount ?? 0)
        update.set(\.path, song.path)

        update.set(\.playCount, song.playCount)
        update.set(\.dateAdded, song.created)
        update.set(\.lastPlayed, song.played)
        update.set(\.starred, song.starred)
        update.set(\.rating, song.userRating ?? 0)
        update.set(\.bpm, song.bpm ?? 0)
        update.set(\.comment, song.comment)
        update.set(\.isrc, song.isrc.joined(separator: ", "))
        update.set(\.isCompilation, album?.isCompilation ?? false)

        update.set(\.trackGain, song.replayGain?.trackGain)
        update.set(\.albumGain, song.replayGain?.albumGain)
        update.set(\.trackPeak, song.replayGain?.trackPeak)
        update.set(\.albumPeak, song.replayGain?.albumPeak)

        update.set(\.searchText, SortKey.searchText(
            [song.title, artistName, albumName, albumArtistName] + credits.map(\.name) + song.genres
        ))
        return update.changed
    }

    static func credits(of song: Song, lookups: SyncLookups) -> [ArtistCredit] {
        let listed: [(id: String?, name: String)] = song.artists.isEmpty
            ? [(song.artistID, song.artist ?? "")]
            : song.artists.map { ($0.id.isEmpty ? nil : $0.id, $0.name) }
        var seen = Set<String>()
        return listed.compactMap { artist in
            guard !artist.name.isEmpty else { return nil }
            let credit = ArtistCredit(
                id: artist.id, name: artist.name, sortName: lookups.artistSortName(id: artist.id, name: artist.name)
            )
            return seen.insert(credit.key).inserted ? credit : nil
        }
    }
}

extension LibraryGenre {
    @discardableResult
    func apply(_ genre: Genre) -> Bool {
        var update = Updater(self)
        update.set(\.sortName, SortKey.make(genre.name))
        update.set(\.songCount, genre.songCount)
        update.set(\.albumCount, genre.albumCount)
        return update.changed
    }
}

extension LibraryPlaylist {
    @discardableResult
    func apply(_ detail: PlaylistDetail) -> Bool {
        let playlist = detail.playlist
        var update = Updater(self)
        update.set(\.name, playlist.name)
        update.set(\.sortName, SortKey.make(playlist.name))
        update.set(\.comment, playlist.comment)
        update.set(\.owner, playlist.owner)
        update.set(\.isPublic, playlist.isPublic)
        update.set(\.isReadOnly, playlist.isReadOnly)
        update.set(\.songCount, playlist.songCount)
        update.set(\.duration, playlist.duration)
        update.set(\.created, playlist.created)
        update.set(\.changed, playlist.changed)
        update.set(\.coverArt, playlist.coverArt)
        update.set(\.trackIDs, detail.songs.map(\.id))
        return update.changed
    }
}

