import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import NavidromeKit

/// Sizes in which covers are requested. A few fixed steps keep the cache small.
public enum CoverSize: Sendable, Hashable, CaseIterable {
    /// For list rows.
    case thumbnail
    /// For the album grid.
    case grid
    /// For "Now Playing" and detail views.
    case large
    /// Unchanged, as stored on the server.
    case original

    /// Edge length in pixels (already accounting for Retina), `nil` for the original.
    public var pixels: Int? {
        switch self {
        case .thumbnail: 96
        case .grid: 400
        case .large: 1000
        case .original: nil
        }
    }

    var name: String {
        pixels.map(String.init) ?? "original"
    }
}

/// Loads covers from the server and keeps them on disk and (decoded) in memory.
///
/// Navidrome appends a checksum to cover IDs; when a cover changes, its ID changes.
/// That is why entries never expire on their own; `prune` removes ones not used for a long time.
public actor CoverArtCache {
    private let client: SubsonicClient
    private let directory: URL
    private var inFlight: [String: Task<Data, any Error>] = [:]

    // NSCache is thread-safe according to its documentation.
    private nonisolated(unsafe) let decoded = NSCache<NSString, CGImage>()

    /// Upper limit for decoded images in memory. Memory is scarcer on iPhone and iPad.
    #if os(iOS)
    public static let defaultMemoryLimit = 64 * 1024 * 1024
    #else
    public static let defaultMemoryLimit = 256 * 1024 * 1024
    #endif

    /// - Parameter memoryLimit: Upper limit for decoded images in memory, in bytes.
    public init(client: SubsonicClient, directory: URL, memoryLimit: Int = CoverArtCache.defaultMemoryLimit) {
        self.client = client
        self.directory = directory
        decoded.totalCostLimit = memoryLimit
    }

    public init(client: SubsonicClient, location: LibraryLocation) {
        self.init(client: client, directory: location.coversDirectory)
    }

    // MARK: - Loading

    /// Image data of a cover: from disk, otherwise from the server. Concurrent requests for
    /// the same cover trigger only one fetch.
    public func data(id: String, size: CoverSize) async throws -> Data {
        let key = Self.key(id: id, size: size)
        let file = directory.appending(path: key)

        if let data = try? Data(contentsOf: file), !data.isEmpty {
            // Remember the access time, so `prune` first removes what nobody has looked at for a long time.
            try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: file.path)
            return data
        }
        if let task = inFlight[key] {
            return try await task.value
        }

        let task = Task { [client] in
            try await client.coverArt(id: id, size: size.pixels)
        }
        inFlight[key] = task
        defer { inFlight[key] = nil }

        let data = try await task.value
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        return data
    }

    /// Decoded image, ready to draw. Decoding does not run on the main thread.
    public nonisolated func image(id: String, size: CoverSize) async throws -> CGImage {
        let key = Self.key(id: id, size: size) as NSString
        if let image = decoded.object(forKey: key) {
            return image
        }
        let data = try await data(id: id, size: size)
        guard let image = Self.decode(data) else {
            throw CoverArtError.undecodable(id: id)
        }
        decoded.setObject(image, forKey: key, cost: image.bytesPerRow * image.height)
        return image
    }

    /// Already decoded image, without waiting. For a cell's first draw.
    public nonisolated func cachedImage(id: String, size: CoverSize) -> CGImage? {
        decoded.object(forKey: Self.key(id: id, size: size) as NSString)
    }

    // MARK: - Prefetching

    /// Downloads missing covers to disk without decoding them, so grids and lists do not have to
    /// load while scrolling and the images are available without a connection.
    ///
    /// Stops when the task is cancelled, when five fetches in a row fail (the server is then
    /// probably unreachable), or when the cache reaches `byteLimit`.
    ///
    /// - Parameters:
    ///   - ids: Cover IDs; duplicates count once.
    ///   - byteLimit: Upper limit for the whole cache on disk in bytes, `nil` for unlimited.
    ///   - concurrency: At most this many fetches run at the same time.
    ///   - progress: After every fetch: how many of the covers are done (present, downloaded or
    ///     failed) and how many there are in total. Called from any thread.
    public nonisolated func prefetch(
        ids: [String],
        size: CoverSize,
        byteLimit: Int? = nil,
        concurrency: Int = 4,
        progress: (@Sendable (_ done: Int, _ total: Int) -> Void)? = nil
    ) async -> CoverPrefetchSummary {
        var seen = Set<String>()
        let unique = ids.filter { seen.insert($0).inserted }
        let missing = await missing(unique, size: size)
        var summary = CoverPrefetchSummary(requested: unique.count, alreadyCached: unique.count - missing.count)
        guard !missing.isEmpty else { return summary }

        var used = 0
        if let byteLimit {
            used = await diskUsage()
            guard used < byteLimit else {
                summary.stoppedAtLimit = true
                return summary
            }
        }

        var remaining = missing.makeIterator()
        var consecutiveFailures = 0
        await withTaskGroup(of: Int?.self) { group in
            for _ in 0..<max(concurrency, 1) {
                guard let id = remaining.next() else { break }
                group.addTask { try? await self.data(id: id, size: size).count }
            }
            for await bytes in group {
                if let bytes {
                    summary.downloaded += 1
                    used += bytes
                    consecutiveFailures = 0
                } else {
                    summary.failed += 1
                    consecutiveFailures += 1
                }
                progress?(summary.alreadyCached + summary.downloaded + summary.failed, summary.requested)

                if Task.isCancelled || consecutiveFailures >= 5 {
                    summary.wasInterrupted = true
                    group.cancelAll()
                    break
                }
                if let byteLimit, used >= byteLimit {
                    summary.stoppedAtLimit = true
                    group.cancelAll()
                    break
                }
                if let id = remaining.next() {
                    group.addTask { try? await self.data(id: id, size: size).count }
                }
            }
        }
        return summary
    }

    /// The covers from `ids` that are not on disk yet.
    private func missing(_ ids: [String], size: CoverSize) -> [String] {
        ids.filter { id in
            !FileManager.default.fileExists(atPath: directory.appending(path: Self.key(id: id, size: size)).path)
        }
    }

    private static func decode(_ data: Data) -> CGImage? {
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, options)
    }

    // MARK: - Cleanup

    /// Disk space used, in bytes.
    public func diskUsage() -> Int {
        files().reduce(0) { $0 + $1.size }
    }

    /// Deletes the least recently used covers until at most `limit` bytes are used.
    /// - Returns: Number of deleted files.
    @discardableResult
    public func prune(toBytes limit: Int) -> Int {
        var entries = files().sorted { $0.lastUsed < $1.lastUsed }
        var total = entries.reduce(0) { $0 + $1.size }
        var removed = 0
        while total > limit, !entries.isEmpty {
            let entry = entries.removeFirst()
            if (try? FileManager.default.removeItem(at: entry.url)) != nil {
                total -= entry.size
                removed += 1
            }
        }
        return removed
    }

    /// Clears disk and memory.
    public func removeAll() {
        try? FileManager.default.removeItem(at: directory)
        decoded.removeAllObjects()
    }

    private struct Entry {
        var url: URL
        var size: Int
        var lastUsed: Date
    }

    private func files() -> [Entry] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles
        )) ?? []
        return urls.compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys), let size = values.fileSize else { return nil }
            return Entry(url: url, size: size, lastUsed: values.contentModificationDate ?? .distantPast)
        }
    }

    /// File name: cover IDs contain characters such as `:`, so a checksum is used instead of the ID itself.
    static func key(id: String, size: CoverSize) -> String {
        let digest = SHA256.hash(data: Data(id.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return "\(digest)-\(size.name)"
    }
}

/// What `CoverArtCache.prefetch` did.
public struct CoverPrefetchSummary: Sendable, Hashable {
    /// How many distinct covers were requested.
    public var requested: Int
    /// How many of them were already on disk.
    public var alreadyCached: Int
    public var downloaded = 0
    public var failed = 0
    /// The cache's upper limit was reached; the rest is still missing.
    public var stoppedAtLimit = false
    /// Cancelled, or the server was unreachable; the rest is still missing.
    public var wasInterrupted = false

    /// All requested covers are now on disk.
    public var isComplete: Bool { alreadyCached + downloaded == requested }

    public init(requested: Int, alreadyCached: Int) {
        self.requested = requested
        self.alreadyCached = alreadyCached
    }
}

public enum CoverArtError: Error, Sendable, Hashable {
    /// The server returned data that is not a readable image.
    case undecodable(id: String)
}
