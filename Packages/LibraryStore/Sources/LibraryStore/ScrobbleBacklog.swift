import Foundation
import NavidromeKit

/// Played tracks the server does not know about yet.
///
/// Every play goes in here first and is then reported, oldest first. If the server is unreachable,
/// the play stays queued (even across a restart) and goes out with its original time on the next
/// attempt.
public actor ScrobbleBacklog {
    public struct Entry: Codable, Sendable, Hashable {
        public var trackID: String
        public var playedAt: Date

        public init(trackID: String, playedAt: Date) {
            self.trackID = trackID
            self.playedAt = playedAt
        }
    }

    /// The app keeps no more than this; beyond it the oldest are dropped.
    public static let capacity = 5000

    private let fileURL: URL
    private var entries: [Entry]
    private var isSending = false

    /// The file lives next to the server's mirror.
    public init(location: LibraryLocation) {
        self.init(fileURL: location.supportDirectory.appending(path: "scrobbles.json"))
    }

    public init(fileURL: URL) {
        self.fileURL = fileURL
        entries = (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    /// What has not been reported yet, oldest first.
    public var pending: [Entry] { entries }

    /// Remembers the play and tries to report everything queued.
    /// - Returns: `true` if nothing is pending afterwards.
    @discardableResult
    public func submit(trackID: String, playedAt: Date, using client: SubsonicClient) async -> Bool {
        entries.append(Entry(trackID: trackID, playedAt: playedAt))
        if entries.count > Self.capacity { entries.removeFirst(entries.count - Self.capacity) }
        save()
        return await flush(using: client)
    }

    /// Reports everything queued. Stops at the first connection error; the rest stays queued.
    /// - Returns: `true` if nothing is pending afterwards.
    @discardableResult
    public func flush(using client: SubsonicClient) async -> Bool {
        // If a pass is already running, it picks up the new entries.
        guard !isSending else { return false }
        isSending = true
        defer { isSending = false }

        while let entry = entries.first {
            do {
                try await client.scrobble(songID: entry.trackID, at: entry.playedAt, submission: true)
            } catch let error as NavidromeError {
                // Unreachable or not signed in: try again later. Anything else (the track no longer
                // exists) will not work next time either.
                if error.isConnectivityProblem || error.isAuthenticationFailure { return false }
            } catch {
                return false
            }
            // Something may have been appended in the meantime; the same entry is still at the front.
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
            // Then what is in memory applies; the next save tries again.
        }
    }
}
