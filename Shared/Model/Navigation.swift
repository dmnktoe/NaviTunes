import Foundation

// Navigation selections and destinations as plain values: both apps (macOS and iOS) remember them
// and pass them between model and views.

/// What can be selected in the sidebar.
enum SidebarItem: Hashable {
    case music
    case artists
    case albums
    case genres
    case server
    case smart(SmartList)
    case playlist(String)
}

extension SidebarItem {
    /// The selection as text, so the app can remember it until the next launch.
    var storageKey: String {
        switch self {
        case .music: "music"
        case .artists: "artists"
        case .albums: "albums"
        case .genres: "genres"
        case .server: "server"
        case .smart(let list): "smart:" + list.rawValue
        case .playlist(let id): "playlist:" + id
        }
    }

    init?(storageKey: String) {
        switch storageKey {
        case "music": self = .music
        case "artists": self = .artists
        case "albums": self = .albums
        case "genres": self = .genres
        case "server": self = .server
        default:
            if let list = SmartList(rawValue: String(storageKey.dropFirst("smart:".count))), storageKey.hasPrefix("smart:") {
                self = .smart(list)
            } else if storageKey.hasPrefix("playlist:") {
                self = .playlist(String(storageKey.dropFirst("playlist:".count)))
            } else {
                return nil
            }
        }
    }
}

/// What is selected in the column browser. `nil` means “All”.
struct BrowserSelection: Hashable {
    var genre: String?
    var artistKey: String?
    var albumID: String?

    var isEmpty: Bool { genre == nil && artistKey == nil && albumID == nil }
}
