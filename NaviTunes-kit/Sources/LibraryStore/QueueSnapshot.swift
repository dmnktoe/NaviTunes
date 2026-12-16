import Foundation
import NavidromeKit

/// The play queue as it is kept between launches: which tracks in which order, which one is current,
/// and where playback stood in it.
public struct QueueSnapshot: Codable, Sendable, Hashable {
    /// Track IDs in playback order.
    public var trackIDs: [String]
    /// Track IDs in the order they were added; only while shuffled (otherwise the same as `trackIDs`).
    public var sourceTrackIDs: [String]?
    /// Index of the current track in `trackIDs`.
    public var currentIndex: Int?
    /// Seconds into the current track.
    public var position: TimeInterval
    public var isShuffled: Bool
    /// `PlayQueue.RepeatMode.rawValue`.
    public var repeatMode: String
    public var savedAt: Date

    public init(
        trackIDs: [String], sourceTrackIDs: [String]? = nil, currentIndex: Int?, position: TimeInterval,
        isShuffled: Bool, repeatMode: String, savedAt: Date
    ) {
        self.trackIDs = trackIDs
        self.sourceTrackIDs = sourceTrackIDs
        self.currentIndex = currentIndex
        self.position = position
        self.isShuffled = isShuffled
        self.repeatMode = repeatMode
        self.savedAt = savedAt
    }

    /// A queue the server keeps (`getPlayQueue`). The server knows neither shuffle nor repeat: those
    /// stay as they are on the device, and the server's order counts as the source order.
    public init(
        serverTrackIDs: [String], currentTrackID: String?, positionMilliseconds: Int, changed: Date,
        isShuffled: Bool, repeatMode: String
    ) {
        let index = currentTrackID.flatMap { serverTrackIDs.firstIndex(of: $0) }
        self.init(
            trackIDs: serverTrackIDs, sourceTrackIDs: nil,
            currentIndex: index ?? (serverTrackIDs.isEmpty ? nil : 0),
            // A current track that isn't in the list says nothing about the position in the first one.
            position: index == nil ? 0 : max(0, Double(positionMilliseconds) / 1000),
            isShuffled: isShuffled, repeatMode: repeatMode, savedAt: changed
        )
    }

    public init(server queue: PlayQueue, isShuffled: Bool, repeatMode: String) {
        self.init(
            serverTrackIDs: queue.songs.map(\.id), currentTrackID: queue.currentSongID,
            positionMilliseconds: queue.positionMilliseconds, changed: queue.changed ?? .distantPast,
            isShuffled: isShuffled, repeatMode: repeatMode
        )
    }

    public var isEmpty: Bool { trackIDs.isEmpty }

    public var currentTrackID: String? {
        currentIndex.flatMap { trackIDs.indices.contains($0) ? trackIDs[$0] : nil }
    }

    /// The queue without the tracks `isKnown` rejects (no longer in the library), or `nil` if none
    /// is left. If the current track is gone, the next remaining one becomes current, from its start;
    /// if nothing remains after it, the last remaining one.
    public func keeping(_ isKnown: (String) -> Bool) -> QueueSnapshot? {
        var kept: [String] = []
        var current: Int?
        var keepsPosition = false
        for (index, trackID) in trackIDs.enumerated() where isKnown(trackID) {
            if current == nil, let currentIndex, index >= currentIndex {
                current = kept.count
                keepsPosition = index == currentIndex
            }
            kept.append(trackID)
        }
        guard !kept.isEmpty else { return nil }
        if current == nil, currentIndex != nil { current = kept.count - 1 }

        var result = self
        result.trackIDs = kept
        result.sourceTrackIDs = sourceTrackIDs?.filter(isKnown)
        result.currentIndex = current
        if !keepsPosition { result.position = 0 }
        return result
    }

    /// `true` if the queue saved on the server should replace the one on the device: it has tracks,
    /// another app saved it (this app's own saves are already on the device), and it is newer than
    /// the device's save.
    public static func prefersServer(
        local: QueueSnapshot?, serverChanged: Date?, serverChangedBy: String?, serverHasTracks: Bool, clientName: String
    ) -> Bool {
        guard serverHasTracks, let serverChanged, serverChangedBy != clientName else { return false }
        guard let local, !local.isEmpty else { return true }
        return serverChanged > local.savedAt
    }

    /// What goes to the server: at most `limit` tracks, a few before the current one and the rest after it.
    public func serverWindow(limit: Int) -> (trackIDs: [String], currentTrackID: String?) {
        guard limit > 0, trackIDs.count > limit else { return (trackIDs, currentTrackID) }
        let current = currentIndex ?? 0
        let start = max(0, min(current - limit / 10, trackIDs.count - limit))
        return (Array(trackIDs[start..<(start + limit)]), currentTrackID)
    }
}

/// The saved play queue of a server, in a small file next to its mirror.
public struct QueueSnapshotFile: Sendable {
    public let url: URL

    public init(location: LibraryLocation) {
        self.init(url: location.supportDirectory.appending(path: "playqueue.json"))
    }

    public init(url: URL) {
        self.url = url
    }

    /// The saved queue, `nil` if there is none or it can't be read.
    public func load() -> QueueSnapshot? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(QueueSnapshot.self, from: data)
    }

    /// Saves the queue; an empty queue (or `nil`) removes the file.
    /// - Returns: `false` if writing failed.
    @discardableResult
    public func save(_ snapshot: QueueSnapshot?) -> Bool {
        do {
            if let snapshot, !snapshot.isEmpty {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
            } else if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
                try FileManager.default.removeItem(at: url)
            }
            return true
        } catch {
            return false
        }
    }
}
