import Foundation

/// What is missing in the library: track numbers on albums, and genre, year or cover on tracks.
public struct LibraryGaps: Sendable, Hashable {
    /// A disc of an album whose track numbers have holes.
    public struct MissingTracks: Sendable, Hashable, Identifiable {
        public var albumID: String?
        public var album: String
        public var albumArtist: String
        /// `0` when the files carry no disc number.
        public var disc: Int
        /// The missing numbers, ascending.
        public var missing: [Int]
        /// The highest track number on the disc.
        public var highest: Int
        /// IDs of the tracks the disc has, in track order.
        public var trackIDs: [String]

        public var id: String { (albumID ?? "name:" + album + "\u{1F}" + albumArtist) + "#\(disc)" }

        public init(albumID: String?, album: String, albumArtist: String, disc: Int, missing: [Int], highest: Int, trackIDs: [String]) {
            self.albumID = albumID
            self.album = album
            self.albumArtist = albumArtist
            self.disc = disc
            self.missing = missing
            self.highest = highest
            self.trackIDs = trackIDs
        }
    }

    /// Tracks of one album that share a gap (no genre, no year or no cover).
    public struct AlbumTracks: Sendable, Hashable, Identifiable {
        public var albumID: String?
        public var album: String
        public var albumArtist: String
        /// In disc and track order.
        public var tracks: [TrackRow]

        public var id: String { albumID ?? "name:" + album + "\u{1F}" + albumArtist }

        public init(albumID: String?, album: String, albumArtist: String, tracks: [TrackRow]) {
            self.albumID = albumID
            self.album = album
            self.albumArtist = albumArtist
            self.tracks = tracks
        }
    }

    public var missingTracks: [MissingTracks]
    public var withoutGenre: [AlbumTracks]
    public var withoutYear: [AlbumTracks]
    public var withoutCover: [AlbumTracks]

    public init(missingTracks: [MissingTracks], withoutGenre: [AlbumTracks], withoutYear: [AlbumTracks], withoutCover: [AlbumTracks]) {
        self.missingTracks = missingTracks
        self.withoutGenre = withoutGenre
        self.withoutYear = withoutYear
        self.withoutCover = withoutCover
    }

    public var isEmpty: Bool {
        missingTracks.isEmpty && withoutGenre.isEmpty && withoutYear.isEmpty && withoutCover.isEmpty
    }

    /// Examines all tracks. Albums appear sorted by album artist and name.
    public static func find(in tracks: [TrackRow]) -> LibraryGaps {
        let albums = Self.albums(tracks)
        var missing: [MissingTracks] = []
        var withoutGenre: [AlbumTracks] = []
        var withoutYear: [AlbumTracks] = []
        var withoutCover: [AlbumTracks] = []

        for album in albums {
            missing += missingNumbers(in: album)
            let noGenre = album.tracks.filter { $0.genre.isEmpty && $0.genresJoined.isEmpty }
            if !noGenre.isEmpty { withoutGenre.append(album.with(noGenre)) }
            let noYear = album.tracks.filter { $0.year <= 0 }
            if !noYear.isEmpty { withoutYear.append(album.with(noYear)) }
            let noCover = album.tracks.filter { ($0.coverArt ?? "").isEmpty }
            if !noCover.isEmpty { withoutCover.append(album.with(noCover)) }
        }
        return LibraryGaps(missingTracks: missing, withoutGenre: withoutGenre, withoutYear: withoutYear, withoutCover: withoutCover)
    }

    /// Per disc: numbers present, and the highest number is larger than the number of distinct numbers.
    static func missingNumbers(in album: AlbumTracks) -> [MissingTracks] {
        var discs: [Int: [TrackRow]] = [:]
        for track in album.tracks { discs[track.discNumber, default: []].append(track) }
        var result: [MissingTracks] = []
        for disc in discs.keys.sorted() {
            let tracks = discs[disc] ?? []
            let numbers = Set(tracks.map(\.trackNumber).filter { $0 > 0 })
            guard let highest = numbers.max(), highest > numbers.count else { continue }
            let missing = (1...highest).filter { !numbers.contains($0) }
            result.append(MissingTracks(
                albumID: album.albumID, album: album.album, albumArtist: album.albumArtist, disc: disc,
                missing: missing, highest: highest, trackIDs: tracks.map(\.id)
            ))
        }
        return result
    }

    /// Tracks grouped by album (the ID, or album and album artist for tracks without one).
    private static func albums(_ tracks: [TrackRow]) -> [AlbumTracks] {
        var groups: [String: [TrackRow]] = [:]
        for track in tracks {
            let key = track.albumID ?? "name:" + SortKey.fold(track.album) + "\u{1F}" + SortKey.fold(track.albumArtist)
            groups[key, default: []].append(track)
        }
        return groups.values
            .map { tracks in
                let sorted = tracks.sorted { ($0.discNumber, $0.trackNumber, $0.sortTitle, $0.id) < ($1.discNumber, $1.trackNumber, $1.sortTitle, $1.id) }
                let first = sorted[0]
                return AlbumTracks(albumID: first.albumID, album: first.album, albumArtist: first.albumArtist, tracks: sorted)
            }
            .sorted { lhs, rhs in
                let left = lhs.tracks[0]
                let right = rhs.tracks[0]
                return (left.albumArtistSort, left.albumSort, lhs.id) < (right.albumArtistSort, right.albumSort, rhs.id)
            }
    }
}

extension LibraryGaps.AlbumTracks {
    fileprivate func with(_ tracks: [TrackRow]) -> Self {
        Self(albumID: albumID, album: album, albumArtist: albumArtist, tracks: tracks)
    }
}
