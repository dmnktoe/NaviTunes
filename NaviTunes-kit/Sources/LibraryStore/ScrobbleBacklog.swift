import Foundation
import NavidromeKit

public actor ScrobbleBacklog {
    public struct Entry: Codable, Sendable, Hashable {
        public var trackID: String
        public var playedAt: Date

        public init(trackID: String, playedAt: Date) {
            self.trackID = trackID
            self.playedAt = playedAt
        }
    }

    public static let capacity = 5000

    private let fileURL: URL
    private var entries: [Entry]
    private var isSending = false

    public init(location: LibraryLocation) {
        self.init(fileURL: location.supportDirectory.appending(path: "scrobbles.json"))
    }

    public init(fileURL: URL) {
        self.fileURL = fileURL
        entries = (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    public var pending: [Entry] { entries }

    @discardableResult
    public func submit(trackID: String, playedAt: Date, using client: SubsonicClient) async -> Bool {
        entries.append(Entry(trackID: trackID, playedAt: playedAt))
        if entries.count > Self.capacity { entries.removeFirst(entries.count - Self.capacity) }
        save()
        return await flush(using: client)
    }

    @discardableResult
    public func flush(using client: SubsonicClient) async -> Bool {
        guard !isSending else { return false }
        isSending = true
        defer { isSending = false }

        while let entry = entries.first {
            do {
                try await client.scrobble(songID: entry.trackID, at: entry.playedAt, submission: true)
            } catch let error as NavidromeError {
                if error.isConnectivityProblem || error.isAuthenticationFailure { return false }
            } catch {
                return false
            }
            if entries.first == entry { entries.removeFirst() }
            save()
        }
        return true
    }

    private func save() {
        do {
            if entries.isEmpty {
                if FileManager.default.fileExists(atPath: fileURL.path(percentEncoded: false)) {
                    try FileManager.default.removeItem(at: fileURL)
                }
            } else {
                try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(entries).write(to: fileURL, options: .atomic)
            }
        } catch {
        }
    }
}

