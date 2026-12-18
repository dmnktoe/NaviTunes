import Foundation

public nonisolated struct ReleaseTrack: Sendable, Identifiable, Equatable {
    public let disc: Int
    public let position: Int
    public let number: String
    public let title: String

    public var id: String { "\(disc):\(position)" }
}

extension MusicBrainz {
    private static let releases = ReleaseTrackCache()

    public static func tracks(releaseID: String) async -> [ReleaseTrack] {
        guard let id = UUID(uuidString: releaseID) else { return [] }
        let userAgent = "yl33lyMusic/\(AppProfile.version) ( \(AppProfile.repositoryURL.absoluteString) )"
        return await releases.tracks(for: id, userAgent: userAgent)
    }
}

private actor ReleaseTrackCache {
    private var cached: [UUID: [ReleaseTrack]] = [:]
    private var pending: [UUID: Task<[ReleaseTrack]?, Never>] = [:]
    private var nextRequest = ContinuousClock.now

    func tracks(for id: UUID, userAgent: String) async -> [ReleaseTrack] {
        if let tracks = cached[id] { return tracks }
        if let task = pending[id] { return await task.value ?? [] }
        let start = max(nextRequest, .now)
        nextRequest = start.advanced(by: .seconds(1))
        let task = Task {
            try? await ContinuousClock().sleep(until: start)
            return try? await Self.fetch(id, userAgent: userAgent)
        }
        pending[id] = task
        let result = await task.value
        pending[id] = nil
        if let result { cached[id] = result }
        return result ?? []
    }

    private static func fetch(_ id: UUID, userAgent: String) async throws -> [ReleaseTrack] {
        let url = URL(string: "https://musicbrainz.org/ws/2/release/\(id.uuidString.lowercased())?inc=recordings&fmt=json")!
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Release.self, from: data).media.flatMap { medium in
            medium.tracks.map {
                ReleaseTrack(disc: medium.position, position: $0.position, number: $0.number, title: $0.title)
            }
        }
    }

    private nonisolated struct Release: Decodable {
        struct Medium: Decodable {
            struct Track: Decodable {
                let position: Int
                let number: String
                let title: String
            }
            let position: Int
            let tracks: [Track]
        }
        let media: [Medium]
    }
}
