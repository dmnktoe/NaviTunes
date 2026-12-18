import Foundation

public enum WidgetLink: Hashable, Sendable {
    case nowPlaying
    case mostPlayed
    case album(String)

    public static let scheme = "yl33ly-music"

    public var url: URL? {
        var components = URLComponents()
        components.scheme = Self.scheme
        switch self {
        case .nowPlaying:
            components.host = Host.nowPlaying
        case .mostPlayed:
            components.host = Host.mostPlayed
        case .album(let id):
            components.host = Host.album
            components.queryItems = [URLQueryItem(name: Self.idItem, value: id)]
        }
        return components.url
    }

    public init?(url: URL) {
        guard url.scheme == Self.scheme, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        switch components.host {
        case Host.nowPlaying:
            self = .nowPlaying
        case Host.mostPlayed:
            self = .mostPlayed
        case Host.album:
            guard let id = components.queryItems?.first(where: { $0.name == Self.idItem })?.value, !id.isEmpty else {
                return nil
            }
            self = .album(id)
        default:
            return nil
        }
    }

    private enum Host {
        static let nowPlaying = "now-playing"
        static let mostPlayed = "most-played"
        static let album = "album"
    }

    private static let idItem = "id"
}
