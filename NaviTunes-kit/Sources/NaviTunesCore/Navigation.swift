import Foundation

// Navigation selections and destinations as plain values: both apps (macOS and iOS) remember them
// and pass them between model and views.

/// What can be selected in the sidebar.
public enum SidebarItem: Hashable {
    case music
    case artists
    case albums
    case genres
    case server
    case radio
    case smart(SmartList)
    case playlist(String)
    /// A smart playlist defined on this device (`SmartPlaylistDefinition.id`).
    case smartPlaylist(String)
}

extension SidebarItem {
    /// The selection as text, so the app can remember it until the next launch.
    public var storageKey: String {
        switch self {
        case .music: "music"
        case .artists: "artists"
        case .albums: "albums"
        case .genres: "genres"
        case .server: "server"
        case .radio: "radio"
        case .smart(let list): "smart:" + list.rawValue
        case .playlist(let id): "playlist:" + id
        case .smartPlaylist(let id): "smartPlaylist:" + id
        }
    }

    public init?(storageKey: String) {
        switch storageKey {
        case "music": self = .music
        case "artists": self = .artists
        case "albums": self = .albums
        case "genres": self = .genres
        case "server": self = .server
        case "radio": self = .radio
        default:
            if let list = SmartList(rawValue: String(storageKey.dropFirst("smart:".count))), storageKey.hasPrefix("smart:") {
                self = .smart(list)
            } else if storageKey.hasPrefix("playlist:") {
                self = .playlist(String(storageKey.dropFirst("playlist:".count)))
            } else if storageKey.hasPrefix("smartPlaylist:") {
                self = .smartPlaylist(String(storageKey.dropFirst("smartPlaylist:".count)))
            } else {
                return nil
            }
        }
    }
}

/// What is selected in the column browser. `nil` means “All”.
public struct BrowserSelection: Hashable {
    public var genre: String?
    public var artistKey: String?
    public var albumID: String?

    public init(genre: String? = nil, artistKey: String? = nil, albumID: String? = nil) {
        self.genre = genre
        self.artistKey = artistKey
        self.albumID = albumID
    }

    public var isEmpty: Bool { genre == nil && artistKey == nil && albumID == nil }
}

/// A page about one album or one artist, opened on top of the sidebar selection.
public nonisolated enum LibraryPage: Hashable, Sendable {
    case album(String)
    /// Key of the album artist (`AlbumRow.artistKey`, `TrackRow.albumArtistKey`).
    case artist(String)
}
