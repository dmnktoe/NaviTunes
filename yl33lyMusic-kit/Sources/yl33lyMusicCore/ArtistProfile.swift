import Foundation
import os

public nonisolated struct ArtistProfile: Sendable, Hashable {
    public nonisolated enum Kind: Sendable, Hashable {
        case person
        case group

        public var title: String {
            switch self {
            case .person: String(localized: "Solo Artist")
            case .group: String(localized: "Group")
            }
        }
    }

    public var kind: Kind?
    public var area: String?
    public var begin: Int?
    public var end: Int?
    public var links: [ArtistLink]

    public init(kind: Kind? = nil, area: String? = nil, begin: Int? = nil, end: Int? = nil, links: [ArtistLink] = []) {
        self.kind = kind
        self.area = area
        self.begin = begin
        self.end = end
        self.links = links
    }

    public var activeYears: String? {
        switch (begin, end) {
        case (let begin?, let end?): "\(begin)–\(end)"
        case (let begin?, nil): String(localized: "since \(String(begin))")
        default: nil
        }
    }

    init(_ artist: MusicBrainzArtist) {
        switch artist.type?.lowercased() {
        case "person": kind = .person
        case "group", "orchestra", "choir": kind = .group
        default: kind = nil
        }
        area = artist.beginArea?.name ?? artist.area?.name
        begin = Self.year(artist.lifeSpan?.begin)
        end = Self.year(artist.lifeSpan?.end)
        var seen = Set<ArtistLink.Service>()
        links = (artist.relations ?? [])
            .compactMap { relation in
                relation.url.flatMap { URL(string: $0.resource) }.flatMap { ArtistLink(type: relation.type, url: $0) }
            }
            .filter { seen.insert($0.service).inserted }
            .sorted { $0.service.order < $1.service.order }
    }

    private static func year(_ text: String?) -> Int? {
        text.flatMap { Int($0.prefix(4)) }
    }
}

public nonisolated struct ArtistLink: Sendable, Hashable, Identifiable {
    public nonisolated enum Service: Sendable, Hashable, CaseIterable {
        case website, instagram, x, tiktok, youtube, facebook, spotify, appleMusic, bandcamp, soundcloud, wikipedia, discogs
        case lastFm, musicBrainz

        public var title: String {
            switch self {
            case .website: String(localized: "Website")
            case .instagram: "Instagram"
            case .x: "X"
            case .tiktok: "TikTok"
            case .youtube: "YouTube"
            case .facebook: "Facebook"
            case .spotify: "Spotify"
            case .appleMusic: "Apple Music"
            case .bandcamp: "Bandcamp"
            case .soundcloud: "SoundCloud"
            case .wikipedia: "Wikipedia"
            case .discogs: "Discogs"
            case .lastFm: "Last.fm"
            case .musicBrainz: "MusicBrainz"
            }
        }

        public var systemImage: String {
            switch self {
            case .website: "globe"
            case .instagram: "camera"
            case .x: "text.bubble"
            case .tiktok: "music.note"
            case .youtube: "play.rectangle"
            case .facebook: "person.2"
            case .spotify, .appleMusic: "music.note.list"
            case .bandcamp: "bag"
            case .soundcloud: "waveform"
            case .wikipedia: "book"
            case .discogs: "opticaldisc"
            case .lastFm: "dot.radiowaves.left.and.right"
            case .musicBrainz: "info.circle"
            }
        }

        var order: Int { Self.allCases.firstIndex(of: self) ?? Self.allCases.count }

        static func matching(host: String) -> Service? {
            let host = host.lowercased()
            func on(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
            if on("instagram.com") { return .instagram }
            if on("twitter.com") || on("x.com") { return .x }
            if on("tiktok.com") { return .tiktok }
            if on("youtube.com") || on("youtu.be") { return .youtube }
            if on("facebook.com") { return .facebook }
            if on("spotify.com") { return .spotify }
            if on("music.apple.com") || on("itunes.apple.com") { return .appleMusic }
            if on("bandcamp.com") { return .bandcamp }
            if on("soundcloud.com") { return .soundcloud }
            if on("wikipedia.org") { return .wikipedia }
            if on("discogs.com") { return .discogs }
            if on("last.fm") { return .lastFm }
            return nil
        }
    }

    public let service: Service
    public let url: URL

    public var id: URL { url }

    public init(service: Service, url: URL) {
        self.service = service
        self.url = url
    }

    init?(type: String, url: URL) {
        guard url.scheme == "https" || url.scheme == "http", let host = url.host() else { return nil }
        if type == "official homepage" {
            self.init(service: Service.matching(host: host) ?? .website, url: url)
        } else if let service = Service.matching(host: host) {
            self.init(service: service, url: url)
        } else {
            return nil
        }
    }
}

public enum MusicBrainz {
    private static var profiles: [String: ArtistProfile?] = [:]
    private static let log = Logger(subsystem: AppProfile.bundleID, category: "MusicBrainz")

    public static func artistURL(_ id: String) -> URL? {
        URL(string: "https://musicbrainz.org/artist/\(id)")
    }

    public static func profile(artistID id: String) async -> ArtistProfile? {
        if let known = profiles[id] { return known }
        guard
            let encoded = id.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(["-"])),
            let url = URL(string: "https://musicbrainz.org/ws/2/artist/\(encoded)?inc=url-rels&fmt=json")
        else { return nil }
        var request = URLRequest(url: url)
        request.setValue("yl33lyMusic/\(AppProfile.version) ( \(AppProfile.repositoryURL.absoluteString) )", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let profile = try await fetch(request)
            profiles[id] = profile
            return profile
        } catch {
            if !(error is CancellationError), !Task.isCancelled {
                log.error("Lookup failed: \(error.localizedDescription, privacy: .public)")
                profiles[id] = .some(nil)
            }
            return nil
        }
    }

    @concurrent
    private nonisolated static func fetch(_ request: URLRequest) async throws -> ArtistProfile {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let status = (response as? HTTPURLResponse)?.statusCode, status == 200 else {
            throw URLError(.badServerResponse)
        }
        return ArtistProfile(try JSONDecoder().decode(MusicBrainzArtist.self, from: data))
    }
}

nonisolated struct MusicBrainzArtist: Decodable {
    nonisolated struct Area: Decodable {
        let name: String
    }

    nonisolated struct LifeSpan: Decodable {
        let begin: String?
        let end: String?
    }

    nonisolated struct Relation: Decodable {
        nonisolated struct Link: Decodable {
            let resource: String
        }

        let type: String
        let url: Link?
    }

    let type: String?
    let area: Area?
    let beginArea: Area?
    let lifeSpan: LifeSpan?
    let relations: [Relation]?

    enum CodingKeys: String, CodingKey {
        case type, area, relations
        case beginArea = "begin-area"
        case lifeSpan = "life-span"
    }
}
