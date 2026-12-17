import Foundation

public struct ServerConfiguration: Sendable {
    public enum Credentials: Sendable {
        case password(username: String, password: String)
        case apiKey(String)
    }

    public var baseURL: URL
    public var credentials: Credentials
    public var clientName: String

    public init(baseURL: URL, credentials: Credentials, clientName: String = "yl33ly Music") {
        self.baseURL = baseURL
        self.credentials = credentials
        self.clientName = clientName
    }

    public init(baseURL: URL, username: String, password: String, clientName: String = "yl33ly Music") {
        self.init(
            baseURL: baseURL,
            credentials: .password(username: username, password: password),
            clientName: clientName
        )
    }

    public static func normalizedBaseURL(from input: String) -> URL? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if !text.contains("://") {
            let host = text.split(separator: "/").first.map(String.init) ?? text
            text = (isLocalHost(host) ? "http://" : "https://") + text
        }

        guard var components = URLComponents(string: text),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty
        else { return nil }

        components.scheme = scheme
        components.query = nil
        components.fragment = nil

        var path = components.path
        for suffix in ["/app", "/rest"] {
            if let range = path.range(of: suffix, options: .backwards),
               range.upperBound == path.endIndex || path[range.upperBound] == "/" {
                path = String(path[..<range.lowerBound])
            }
        }
        while path.hasSuffix("/") { path.removeLast() }
        components.path = path

        return components.url
    }

    private static func isLocalHost(_ hostAndPort: String) -> Bool {
        let host = hostAndPort.split(separator: ":").first.map(String.init) ?? hostAndPort
        if host == "localhost" || host.hasSuffix(".local") || host.hasSuffix(".lan") { return true }
        if !host.contains(".") { return true }
        let octets = host.split(separator: ".").compactMap { Int($0) }
        guard octets.count == 4 else { return false }
        switch (octets[0], octets[1]) {
        case (127, _), (10, _), (192, 168), (169, 254): return true
        case (172, 16...31): return true
        case (100, 64...127): return true
        default: return false
        }
    }
}

