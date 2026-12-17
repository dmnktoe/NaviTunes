import Foundation

public enum LibrarySearch {
    public struct Playlist: Sendable, Hashable, Identifiable {
        public let id: String
        public let name: String

        public init(id: String, name: String) {
            self.id = id
            self.name = name
        }
    }

    public struct Artist: Sendable, Hashable, Identifiable {
        public let id: String
        public let name: String
        public let albumCount: Int

        public init(id: String, name: String, albumCount: Int) {
            self.id = id
            self.name = name
            self.albumCount = albumCount
        }
    }

    public enum TopResult: Sendable, Hashable {
        case artist(Artist)
        case album(AlbumRow)
        case track(TrackRow)
        case playlist(Playlist)
    }

    public struct Results: Sendable {
        public var query = ""
        public var top: TopResult?
        public var artists: [Artist] = []
        public var albums: [AlbumRow] = []
        public var tracks: [TrackRow] = []
        public var playlists: [Playlist] = []

        public init() {}

        public var isEmpty: Bool { artists.isEmpty && albums.isEmpty && tracks.isEmpty && playlists.isEmpty }
    }

    @concurrent
    public static func run(
        _ query: String, tracks: [TrackRow], albums: [AlbumRow], playlists: [Playlist] = []
    ) async -> Results {
        results(for: query, tracks: tracks, albums: albums, playlists: playlists)
    }

    public static func results(
        for query: String, tracks: [TrackRow], albums: [AlbumRow], playlists: [Playlist] = []
    ) -> Results {
        var found = Results()
        found.query = query
        let needle = Needle(query)
        guard !needle.words.isEmpty else { return found }

        var albumPlays: [String: Int] = [:]
        var artistPlays: [String: Int] = [:]
        var scoredTracks: [(score: Int, row: TrackRow)] = []
        for row in tracks {
            if let albumID = row.albumID { albumPlays[albumID, default: 0] += row.playCount }
            artistPlays[row.albumArtistKey, default: 0] += row.playCount
            if needle.matches(row.searchText) {
                scoredTracks.append((needle.score(row.title), row))
            }
        }
        scoredTracks.sort { a, b in
            (a.score, b.row.playCount, a.row.sortTitle, a.row.id) < (b.score, a.row.playCount, b.row.sortTitle, b.row.id)
        }

        var scoredAlbums: [(score: Int, plays: Int, row: AlbumRow)] = []
        var artistsByKey: [String: (name: String, sortName: String, albums: Int)] = [:]
        for album in albums {
            if !album.artist.isEmpty {
                artistsByKey[album.artistKey, default: (album.artist, album.artistSort, 0)].albums += 1
            }
            if needle.matches(album.searchText) {
                scoredAlbums.append((needle.score(album.name), albumPlays[album.id] ?? 0, album))
            }
        }
        scoredAlbums.sort { a, b in
            (a.score, b.plays, a.row.sortName, a.row.id) < (b.score, a.plays, b.row.sortName, b.row.id)
        }

        var scoredArtists: [(score: Int, plays: Int, sortName: String, artist: Artist)] = []
        for (key, artist) in artistsByKey where needle.matches(SortKey.fold(artist.name)) {
            scoredArtists.append((
                needle.score(artist.name), artistPlays[key] ?? 0, artist.sortName,
                Artist(id: key, name: artist.name, albumCount: artist.albums)
            ))
        }
        scoredArtists.sort { a, b in
            (a.score, b.plays, a.sortName, a.artist.id) < (b.score, a.plays, b.sortName, b.artist.id)
        }

        var scoredPlaylists: [(score: Int, sortName: String, playlist: Playlist)] = []
        for playlist in playlists {
            let name = SortKey.fold(playlist.name)
            if needle.matches(name) {
                scoredPlaylists.append((needle.score(playlist.name), name, playlist))
            }
        }
        scoredPlaylists.sort { a, b in
            (a.score, a.sortName, a.playlist.id) < (b.score, b.sortName, b.playlist.id)
        }

        let candidates: [(score: Int, top: TopResult)?] = [
            scoredArtists.first.map { ($0.score, .artist($0.artist)) },
            scoredAlbums.first.map { ($0.score, .album($0.row)) },
            scoredTracks.first.map { ($0.score, .track($0.row)) },
            scoredPlaylists.first.map { ($0.score, .playlist($0.playlist)) }
        ]
        found.top = candidates.compactMap { $0 }.min { $0.score < $1.score }?.top

        found.artists = scoredArtists.map(\.artist)
        found.albums = scoredAlbums.map(\.row)
        found.tracks = scoredTracks.map(\.row)
        found.playlists = scoredPlaylists.map(\.playlist)
        return found
    }

    struct Needle {
        let words: [String]
        let phrase: String

        init(_ query: String) {
            words = TrackFilter.words(in: query)
            phrase = words.joined(separator: " ")
        }

        func matches(_ folded: String) -> Bool {
            words.allSatisfy { folded.contains($0) }
        }

        func score(_ name: String) -> Int {
            let name = SortKey.fold(name)
            if name == phrase { return 0 }
            if name.hasPrefix(phrase) { return 1 }
            if Self.startsWord(phrase, in: name) { return 2 }
            if matches(name) { return 3 }
            return 4
        }

        private static func startsWord(_ phrase: String, in name: String) -> Bool {
            var remaining = name.startIndex..<name.endIndex
            while let range = name.range(of: phrase, range: remaining) {
                let before = name[name.index(before: range.lowerBound)]
                if !before.isLetter, !before.isNumber { return true }
                remaining = name.index(after: range.lowerBound)..<name.endIndex
            }
            return false
        }
    }
}
