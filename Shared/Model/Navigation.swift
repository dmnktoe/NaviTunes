import Foundation

// Auswahl und Ziele der Navigation als einfache Werte: Beide Apps (macOS und iOS) merken sie sich
// und reichen sie zwischen Modell und Ansichten herum.

/// Was in der Seitenleiste ausgewählt sein kann.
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
    /// Die Auswahl als Text, damit die App sie sich bis zum nächsten Start merken kann.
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

/// Was im Spaltenbrowser ausgewählt ist. `nil` bedeutet „Alle“.
struct BrowserSelection: Hashable {
    var genre: String?
    var artistKey: String?
    var albumID: String?

    var isEmpty: Bool { genre == nil && artistKey == nil && albumID == nil }
}
