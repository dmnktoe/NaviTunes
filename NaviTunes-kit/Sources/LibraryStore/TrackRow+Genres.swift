import Foundation

extension TrackRow {
    /// All genres of the track, in the server's order (for display; `genre` holds only the first).
    public var genreList: [String] { GenreList.split(genresJoined) }
}
