import Foundation

public enum SidebarItem: Hashable {
    case home
    case music
    case artists
    case albums
    case compilations
    case genres
    case playlists
    case server
    case radio
    case smart(SmartList)
    case playlist(String)
    case smartPlaylist(String)
}

extension SidebarItem {
    public var storageKey: String {
        switch self {
        case .home: "home"
        case .music: "music"
        case .artists: "artists"
        case .albums: "albums"
        case .compilations: "compilations"
        case .genres: "genres"
        case .playlists: "playlists"
        case .server: "server"
        case .radio: "radio"
        case .smart(let list): "smart:" + list.rawValue
        case .playlist(let id): "playlist:" + id
        case .smartPlaylist(let id): "smartPlaylist:" + id
        }
    }

    public init?(storageKey: String) {
        switch storageKey {
        case "home": self = .home
        case "music": self = .music
        case "artists": self = .artists
        case "albums": self = .albums
        case "compilations": self = .compilations
        case "genres": self = .genres
        case "playlists": self = .playlists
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

public nonisolated enum LibraryPage: Hashable, Sendable {
    case album(String)
    case artist(String)
    case genre(String)
    case dailyMix
}

