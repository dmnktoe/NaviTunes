import Foundation

// MARK: - Server

extension SubsonicClient {
    /// Checks reachability and login.
    @discardableResult
    public func ping() async throws -> ServerInfo {
        try await request("ping", payloadKey: nil, as: NoPayload.self).info
    }

    public func openSubsonicExtensions() async throws -> [OpenSubsonicExtension] {
        try await request("getOpenSubsonicExtensions", payloadKey: "openSubsonicExtensions").payload ?? []
    }

    public func musicFolders() async throws -> [MusicFolder] {
        struct Payload: Decodable { let musicFolder: [MusicFolder]? }
        return try await request("getMusicFolders", payloadKey: "musicFolders", as: Payload.self).payload?.musicFolder ?? []
    }

    public func scanStatus() async throws -> ScanStatus {
        try await require("getScanStatus", payloadKey: "scanStatus")
    }

    /// Starts a scan of the music folders (administrators only).
    @discardableResult
    public func startScan(fullScan: Bool = false) async throws -> ScanStatus {
        var query = Query()
        if fullScan { query.add("fullScan", true) }
        return try await require("startScan", query, payloadKey: "scanStatus")
    }
}

// MARK: - Library

extension SubsonicClient {
    public func artists(musicFolderID: String? = nil) async throws -> ArtistIndex {
        var query = Query()
        query.add("musicFolderId", musicFolderID)
        return try await require("getArtists", query, payloadKey: "artists")
    }

    public func artist(id: String) async throws -> ArtistDetail {
        var query = Query()
        query.add("id", id)
        return try await require("getArtist", query, payloadKey: "artist")
    }

    public func album(id: String) async throws -> AlbumDetail {
        var query = Query()
        query.add("id", id)
        return try await require("getAlbum", query, payloadKey: "album")
    }

    public func song(id: String) async throws -> Song {
        var query = Query()
        query.add("id", id)
        return try await require("getSong", query, payloadKey: "song")
    }

    public func genres() async throws -> [Genre] {
        struct Payload: Decodable { let genre: [Genre]? }
        return try await request("getGenres", payloadKey: "genres", as: Payload.self).payload?.genre ?? []
    }

    /// One page of the album list. An empty result means there are no more albums.
    public func albumList(
        _ type: AlbumListType,
        size: Int = 50,
        offset: Int = 0,
        musicFolderID: String? = nil
    ) async throws -> [Album] {
        struct Payload: Decodable { let album: [Album]? }
        var query = Query()
        query.add("type", type.apiName)
        query.add("size", size)
        query.add("offset", offset)
        switch type {
        case .byYear(let from, let to):
            query.add("fromYear", from)
            query.add("toYear", to)
        case .byGenre(let genre):
            query.add("genre", genre)
        default:
            break
        }
        query.add("musicFolderId", musicFolderID)
        return try await request("getAlbumList2", query, payloadKey: "albumList2", as: Payload.self).payload?.album ?? []
    }

    public func randomSongs(
        size: Int = 50,
        genre: String? = nil,
        fromYear: Int? = nil,
        toYear: Int? = nil
    ) async throws -> [Song] {
        struct Payload: Decodable { let song: [Song]? }
        var query = Query()
        query.add("size", size)
        query.add("genre", genre)
        query.add("fromYear", fromYear)
        query.add("toYear", toYear)
        return try await request("getRandomSongs", query, payloadKey: "randomSongs", as: Payload.self).payload?.song ?? []
    }

    /// Songs similar to a song, album or artist.
    public func similarSongs(id: String, count: Int = 50) async throws -> [Song] {
        struct Payload: Decodable { let song: [Song]? }
        var query = Query()
        query.add("id", id)
        query.add("count", count)
        return try await request("getSimilarSongs2", query, payloadKey: "similarSongs2", as: Payload.self).payload?.song ?? []
    }

    public func starred() async throws -> SearchResult {
        try await request("getStarred2", payloadKey: "starred2").payload ?? .empty
    }

    /// Full-text search. With an empty query Navidrome returns everything, page by page via the offsets:
    /// this is how the whole library is synced.
    public func search(
        _ text: String,
        artistCount: Int = 20,
        artistOffset: Int = 0,
        albumCount: Int = 20,
        albumOffset: Int = 0,
        songCount: Int = 20,
        songOffset: Int = 0
    ) async throws -> SearchResult {
        var query = Query()
        query.add("query", text)
        query.add("artistCount", artistCount)
        query.add("artistOffset", artistOffset)
        query.add("albumCount", albumCount)
        query.add("albumOffset", albumOffset)
        query.add("songCount", songCount)
        query.add("songOffset", songOffset)
        return try await request("search3", query, payloadKey: "searchResult3").payload ?? .empty
    }

    /// Lyrics (OpenSubsonic extension `songLyrics`).
    public func lyrics(songID: String) async throws -> [StructuredLyrics] {
        struct Payload: Decodable { let structuredLyrics: [StructuredLyrics]? }
        var query = Query()
        query.add("id", songID)
        return try await request("getLyricsBySongId", query, payloadKey: "lyricsList", as: Payload.self)
            .payload?.structuredLyrics ?? []
    }

    public func internetRadioStations() async throws -> [InternetRadioStation] {
        struct Payload: Decodable { let internetRadioStation: [InternetRadioStation]? }
        return try await request("getInternetRadioStations", payloadKey: "internetRadioStations", as: Payload.self)
            .payload?.internetRadioStation ?? []
    }
}

// MARK: - Favorites, ratings, play counts

extension SubsonicClient {
    public func star(songIDs: [String] = [], albumIDs: [String] = [], artistIDs: [String] = []) async throws {
        try await perform("star", Self.starQuery(songIDs, albumIDs, artistIDs))
    }

    public func unstar(songIDs: [String] = [], albumIDs: [String] = [], artistIDs: [String] = []) async throws {
        try await perform("unstar", Self.starQuery(songIDs, albumIDs, artistIDs))
    }

    private static func starQuery(_ songIDs: [String], _ albumIDs: [String], _ artistIDs: [String]) -> Query {
        var query = Query()
        query.add("id", songIDs)
        query.add("albumId", albumIDs)
        query.add("artistId", artistIDs)
        return query
    }

    /// Rating from 1 to 5 stars; `0` removes it. Works for songs, albums and artists.
    public func setRating(id: String, rating: Int) async throws {
        var query = Query()
        query.add("id", id)
        query.add("rating", min(max(rating, 0), 5))
        try await perform("setRating", query)
    }

    /// Reports a song as "now playing" (`submission: false`) or as played (`submission: true`).
    public func scrobble(songID: String, at time: Date? = nil, submission: Bool = true) async throws {
        var query = Query()
        query.add("id", songID)
        if let time {
            query.add("time", Int(time.timeIntervalSince1970 * 1000))
        }
        query.add("submission", submission)
        try await perform("scrobble", query)
    }
}

// MARK: - Playlists

extension SubsonicClient {
    public func playlists() async throws -> [Playlist] {
        struct Payload: Decodable { let playlist: [Playlist]? }
        return try await request("getPlaylists", payloadKey: "playlists", as: Payload.self).payload?.playlist ?? []
    }

    public func playlist(id: String) async throws -> PlaylistDetail {
        var query = Query()
        query.add("id", id)
        return try await require("getPlaylist", query, payloadKey: "playlist")
    }

    @discardableResult
    public func createPlaylist(name: String, songIDs: [String] = []) async throws -> PlaylistDetail {
        var query = Query()
        query.add("name", name)
        query.add("songId", songIDs)
        return try await require("createPlaylist", query, payloadKey: "playlist", method: .post)
    }

    /// Replaces the entire contents of a playlist, for example after reordering.
    @discardableResult
    public func replacePlaylistSongs(id: String, songIDs: [String]) async throws -> PlaylistDetail {
        var query = Query()
        query.add("playlistId", id)
        query.add("songId", songIDs)
        return try await require("createPlaylist", query, payloadKey: "playlist", method: .post)
    }

    /// Changes name, comment or visibility, and adds songs or removes them by position.
    public func updatePlaylist(
        id: String,
        name: String? = nil,
        comment: String? = nil,
        isPublic: Bool? = nil,
        addingSongIDs: [String] = [],
        removingIndexes: [Int] = []
    ) async throws {
        var query = Query()
        query.add("playlistId", id)
        query.add("name", name)
        query.add("comment", comment)
        query.add("public", isPublic)
        query.add("songIdToAdd", addingSongIDs)
        query.add("songIndexToRemove", removingIndexes)
        try await perform("updatePlaylist", query, method: .post)
    }

    public func deletePlaylist(id: String) async throws {
        var query = Query()
        query.add("id", id)
        try await perform("deletePlaylist", query)
    }
}

// MARK: - Play queue

extension SubsonicClient {
    /// The play queue stored on the server, `nil` if none is stored.
    public func playQueue() async throws -> PlayQueue? {
        try await request("getPlayQueue", payloadKey: "playQueue").payload
    }

    public func savePlayQueue(songIDs: [String], currentSongID: String?, positionMilliseconds: Int = 0) async throws {
        var query = Query()
        query.add("id", songIDs)
        query.add("current", currentSongID)
        query.add("position", positionMilliseconds)
        try await perform("savePlayQueue", query, method: .post)
    }
}

// MARK: - Audio and covers

/// Target format for streaming.
public enum StreamFormat: Sendable, Hashable {
    /// Original file without transcoding.
    case original
    /// The server transcodes, for example to `mp3`, `aac`, `opus`, `flac` (depending on the Navidrome configuration).
    case transcoded(String)

    var apiName: String {
        switch self {
        case .original: "raw"
        case .transcoded(let name): name
        }
    }
}

extension SubsonicClient {
    /// URL for playing a song.
    /// - Parameters:
    ///   - maxBitRate: Upper limit in kbit/s when transcoding, `nil` for none.
    ///   - timeOffset: Start position in seconds (extension `transcodeOffset`, only when transcoding).
    public func streamURL(
        songID: String,
        format: StreamFormat = .original,
        maxBitRate: Int? = nil,
        timeOffset: Int? = nil
    ) -> URL {
        var query = Query()
        query.add("id", songID)
        query.add("format", format.apiName)
        query.add("maxBitRate", maxBitRate)
        query.add("timeOffset", timeOffset)
        return url("stream", query)
    }

    /// URL of the unmodified original file.
    public func downloadURL(songID: String) -> URL {
        var query = Query()
        query.add("id", songID)
        return url("download", query)
    }

    /// URL of a cover. `id` is the `coverArt` field of an album, song or playlist.
    /// - Parameter size: Edge length in pixels, `nil` for the original size.
    public func coverArtURL(id: String, size: Int? = nil) -> URL {
        var query = Query()
        query.add("id", id)
        query.add("size", size)
        return url("getCoverArt", query)
    }

    /// Loads a cover. The server reports errors here as JSON instead of an image; this is detected.
    public func coverArt(id: String, size: Int? = nil) async throws -> Data {
        var request = URLRequest(url: coverArtURL(id: id, size: size))
        request.setValue("image/*", forHTTPHeaderField: "Accept")

        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.send(request)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw NavidromeError.transport(error.code)
        }

        let contentType = response.value(forHTTPHeaderField: "Content-Type") ?? ""
        if contentType.hasPrefix("image/"), (200..<300).contains(response.statusCode) {
            return data
        }
        if let body = try? JSONDecoder.subsonic(payloadKey: nil)
            .decode(ResponseEnvelope<NoPayload>.self, from: data).response,
           let error = body.error {
            throw NavidromeError.api(error)
        }
        guard (200..<300).contains(response.statusCode) else {
            throw NavidromeError.http(statusCode: response.statusCode)
        }
        throw NavidromeError.decoding(endpoint: "getCoverArt", description: "Unexpected content type: \(contentType)")
    }
}
