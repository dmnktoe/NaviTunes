import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import NavidromeKit

public enum CoverSize: Sendable, Hashable, CaseIterable {
    case thumbnail
    case grid
    case large
    case original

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

public actor CoverArtCache {
    private let client: SubsonicClient
    private let directory: URL
    private var inFlight: [String: Task<Data, any Error>] = [:]

    private nonisolated(unsafe) let decoded = NSCache<NSString, CGImage>()

    #if os(iOS)
    public static let defaultMemoryLimit = 64 * 1024 * 1024
    #else
    public static let defaultMemoryLimit = 256 * 1024 * 1024
    #endif

    public init(client: SubsonicClient, directory: URL, memoryLimit: Int = CoverArtCache.defaultMemoryLimit) {
        self.client = client
        self.directory = directory
        decoded.totalCostLimit = memoryLimit
    }

    public init(client: SubsonicClient, location: LibraryLocation) {
        self.init(client: client, directory: location.coversDirectory)
    }

    // MARK: - Loading

    public func data(id: String, size: CoverSize) async throws -> Data {
        let key = Self.key(id: id, size: size)
        let file = directory.appending(path: key)

        if let data = try? Data(contentsOf: file), !data.isEmpty {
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

    public nonisolated func cachedImage(id: String, size: CoverSize) -> CGImage? {
        decoded.object(forKey: Self.key(id: id, size: size) as NSString)
    }

    // MARK: - Prefetching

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

    public func diskUsage() -> Int {
        files().reduce(0) { $0 + $1.size }
    }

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

    static func key(id: String, size: CoverSize) -> String {
        let digest = SHA256.hash(data: Data(id.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return "\(digest)-\(size.name)"
    }
}

public struct CoverPrefetchSummary: Sendable, Hashable {
    public var requested: Int
    public var alreadyCached: Int
    public var downloaded = 0
    public var failed = 0
    public var stoppedAtLimit = false
    public var wasInterrupted = false

    public var isComplete: Bool { alreadyCached + downloaded == requested }

    public init(requested: Int, alreadyCached: Int) {
        self.requested = requested
        self.alreadyCached = alreadyCached
    }
}

public enum CoverArtError: Error, Sendable, Hashable {
    case undecodable(id: String)
}

