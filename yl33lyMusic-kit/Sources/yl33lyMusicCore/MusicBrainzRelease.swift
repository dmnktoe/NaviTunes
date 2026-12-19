import Foundation
import LibraryStore

public nonisolated struct ReleaseTrack: Sendable, Identifiable, Equatable {
    public let disc: Int
    public let position: Int
    public let number: String
    public let title: String
    public let duration: Int?

    public var id: String { "\(disc):\(position)" }
}

extension MusicBrainz {
    private static let releases = ReleaseTrackCache()

    public static func tracks(releaseID id: UUID) async throws -> [ReleaseTrack] {
        let userAgent = "yl33lyMusic/\(AppProfile.version) ( \(AppProfile.repositoryURL.absoluteString) )"
        return try await releases.tracks(for: id, userAgent: userAgent)
    }
}

private actor ReleaseTrackCache {
    private var cached: [UUID: [ReleaseTrack]] = [:]
    private var pending: [UUID: Task<[ReleaseTrack], Error>] = [:]
    private var nextRequest = ContinuousClock.now

    func tracks(for id: UUID, userAgent: String) async throws -> [ReleaseTrack] {
        if let tracks = cached[id] { return tracks }
        if let task = pending[id] { return try await task.value }
        let start = max(nextRequest, .now)
        nextRequest = start.advanced(by: .seconds(1))
        let task = Task {
            try await ContinuousClock().sleep(until: start)
            return try await Self.fetch(id, userAgent: userAgent)
        }
        pending[id] = task
        defer { pending[id] = nil }
        let result = try await task.value
        cached[id] = result
        return result
    }

    private static func fetch(_ id: UUID, userAgent: String) async throws -> [ReleaseTrack] {
        let url = URL(string: "https://musicbrainz.org/ws/2/release/\(id.uuidString.lowercased())?inc=recordings&fmt=json")!
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try ReleaseTrack.decodeRelease(data)
    }
}

extension ReleaseTrack {
    nonisolated static func decodeRelease(_ data: Data) throws -> [ReleaseTrack] {
        let tracks = try JSONDecoder().decode(Release.self, from: data).media.flatMap { medium in
            medium.tracks.map {
                ReleaseTrack(
                    disc: medium.position, position: $0.position, number: $0.number, title: $0.title,
                    duration: $0.length.map { $0 / 1000 }
                )
            }
        }
        guard !tracks.isEmpty else { throw URLError(.cannotParseResponse) }
        return tracks
    }

    private nonisolated struct Release: Decodable {
        struct Medium: Decodable {
            struct Track: Decodable {
                let position: Int
                let number: String
                let title: String
                let length: Int?
            }
            let position: Int
            let tracks: [Track]
        }
        let media: [Medium]
    }
}

public nonisolated enum ReleaseTrackMatch: Equatable, Sendable {
    case ambiguous
    case matched(missing: [ReleaseTrack], placements: [TrackRow.ID: ReleaseTrack])

    public static func compare(_ local: [TrackRow], with release: [ReleaseTrack]) -> Self {
        let positions = Dictionary(grouping: release, by: \.id)
        guard !local.isEmpty, !release.isEmpty, positions.count == release.count else { return .ambiguous }
        var matched = Set<String>()
        var placements: [TrackRow.ID: ReleaseTrack] = [:]

        for track in local where track.trackNumber > 0 {
            let position = "\(max(track.discNumber, 1)):\(track.trackNumber)"
            guard let candidate = positions[position]?.first, normalized(candidate.title) == normalized(track.title),
                  matched.insert(position).inserted else { return .ambiguous }
        }

        for track in local where track.trackNumber <= 0 {
            let title = normalized(track.title)
            let candidates = release.filter {
                !matched.contains($0.id) && normalized($0.title) == title && (track.discNumber <= 0 || $0.disc == track.discNumber)
            }
            guard candidates.count == 1, let candidate = candidates.first else { return .ambiguous }
            matched.insert(candidate.id)
            placements[track.id] = candidate
        }

        let missing = release.filter { !matched.contains($0.id) }.sorted {
            ($0.disc, $0.position) < ($1.disc, $1.position)
        }
        return .matched(missing: missing, placements: placements)
    }

    private static func normalized(_ title: String) -> String {
        title.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
