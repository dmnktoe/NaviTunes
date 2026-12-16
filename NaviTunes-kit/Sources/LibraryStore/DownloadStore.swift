import Foundation
import NavidromeKit
import Synchronization

public actor DownloadStore {
    public enum State: Sendable, Hashable {
        case notDownloaded
        case queued
        case downloading(Double?)
        case downloaded
        case failed(String)
    }

    public struct Update: Sendable, Hashable {
        public var trackID: String
        public var state: State

        public init(trackID: String, state: State) {
            self.trackID = trackID
            self.state = state
        }
    }

    public struct Request: Sendable, Hashable {
        public var trackID: String
        public var suffix: String
        public var size: Int

        public init(trackID: String, suffix: String, size: Int = 0) {
            self.trackID = trackID
            self.suffix = suffix
            self.size = size
        }

        public init(_ row: TrackRow) {
            self.init(trackID: row.id, suffix: row.suffix, size: row.size)
        }
    }

    private struct Entry: Sendable {
        var fileName: String
        var size: Int
    }

    private final class Shared: Sendable {
        let entries: Mutex<[String: Entry]>
        let observers = Mutex<[UUID: AsyncStream<Update>.Continuation]>([:])

        init(entries: [String: Entry]) {
            self.entries = Mutex(entries)
        }

        func emit(_ update: Update) {
            let continuations = observers.withLock { Array($0.values) }
            for continuation in continuations { continuation.yield(update) }
        }
    }

    private final class Reported: Sendable {
        let fraction = Mutex<Double>(0)
    }

    private struct Running {
        var token: Int
        var task: Task<Void, Never>
    }

    public nonisolated let directory: URL
    private nonisolated let incoming: URL
    private nonisolated let shared: Shared
    private let client: SubsonicClient
    private let maxConcurrentDownloads: Int

    private var pending: [Request] = []
    private var running: [String: Running] = [:]
    private var failures: [String: String] = [:]
    private var nextToken = 0

    public init(client: SubsonicClient, directory: URL, maxConcurrentDownloads: Int = 2) {
        let incoming = directory.appending(path: ".incoming")
        try? FileManager.default.removeItem(at: incoming)
        self.client = client
        self.directory = directory
        self.incoming = incoming
        self.maxConcurrentDownloads = max(maxConcurrentDownloads, 1)
        shared = Shared(entries: DownloadStore.scan(directory))
    }

    public init(client: SubsonicClient, location: LibraryLocation) {
        self.init(client: client, directory: Self.directory(for: location))
    }

    public static func directory(for location: LibraryLocation) -> URL {
        location.supportDirectory.appending(path: "Downloads")
    }

    // MARK: - Reading Without Waiting

    public nonisolated var downloadedIDs: Set<String> {
        shared.entries.withLock { Set($0.keys) }
    }

    public nonisolated func isDownloaded(_ trackID: String) -> Bool {
        shared.entries.withLock { $0[trackID] != nil }
    }

    public nonisolated func localURL(for trackID: String) -> URL? {
        guard let name = shared.entries.withLock({ $0[trackID]?.fileName }) else { return nil }
        return directory.appending(path: name)
    }

    public nonisolated var totalBytes: Int {
        shared.entries.withLock { entries in entries.values.reduce(0) { $0 + $1.size } }
    }

    public nonisolated func updates() -> AsyncStream<Update> {
        let (stream, continuation) = AsyncStream<Update>.makeStream()
        let id = UUID()
        shared.observers.withLock { $0[id] = continuation }
        continuation.onTermination = { [shared] _ in
            _ = shared.observers.withLock { $0.removeValue(forKey: id) }
        }
        return stream
    }

    public func transfers() -> [String: State] {
        var result: [String: State] = [:]
        for (id, reason) in failures { result[id] = .failed(reason) }
        for request in pending { result[request.trackID] = .queued }
        for id in running.keys { result[id] = .downloading(nil) }
        return result
    }

    // MARK: - Changing

    public func enqueue(_ requests: [Request]) {
        for request in requests {
            let id = request.trackID
            guard !isDownloaded(id), running[id] == nil, !pending.contains(where: { $0.trackID == id }) else { continue }
            failures[id] = nil
            pending.append(request)
            shared.emit(Update(trackID: id, state: .queued))
        }
        startNext()
    }

    public func cancel(_ trackIDs: some Sequence<String>) {
        for id in trackIDs {
            let wasQueued = pending.contains { $0.trackID == id }
            pending.removeAll { $0.trackID == id }
            let task = running.removeValue(forKey: id)?.task
            task?.cancel()
            let hadFailed = failures.removeValue(forKey: id) != nil
            if wasQueued || task != nil || hadFailed {
                shared.emit(Update(trackID: id, state: isDownloaded(id) ? .downloaded : .notDownloaded))
            }
        }
        startNext()
    }

    public func cancelAll() {
        cancel(Array(Set(pending.map(\.trackID)).union(running.keys).union(failures.keys)))
    }

    public func remove(_ trackIDs: some Sequence<String>) {
        let ids = Array(trackIDs)
        cancel(ids)
        for id in ids {
            guard let entry = shared.entries.withLock({ $0.removeValue(forKey: id) }) else { continue }
            try? FileManager.default.removeItem(at: directory.appending(path: entry.fileName))
            shared.emit(Update(trackID: id, state: .notDownloaded))
        }
    }

    public func removeAll() {
        cancelAll()
        let removed = shared.entries.withLock { entries -> [String] in
            let ids = Array(entries.keys)
            entries = [:]
            return ids
        }
        try? FileManager.default.removeItem(at: directory)
        for id in removed { shared.emit(Update(trackID: id, state: .notDownloaded)) }
    }

    @discardableResult
    public func prune(keeping trackIDs: Set<String>) -> Int {
        let known = downloadedIDs.union(pending.map(\.trackID)).union(running.keys).union(failures.keys)
        let gone = known.subtracting(trackIDs)
        remove(gone)
        return gone.count
    }

    // MARK: - Downloading

    private func startNext() {
        while running.count < maxConcurrentDownloads, !pending.isEmpty {
            let request = pending.removeFirst()
            nextToken += 1
            let token = nextToken
            let task = Task { await self.download(request, token: token) }
            running[request.trackID] = Running(token: token, task: task)
        }
    }

    private func download(_ request: Request, token: Int) async {
        let id = request.trackID
        let partial = incoming.appending(path: UUID().uuidString)
        let shared = shared
        let initial: Double? = request.size > 0 ? 0 : nil
        shared.emit(Update(trackID: id, state: .downloading(initial)))

        let reported = Reported()
        let fallbackSize = Int64(request.size)
        let result: Result<Void, any Error>
        do {
            try FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
            try await client.downloadSong(id: id, to: partial) { received, expected in
                guard !Task.isCancelled, let total = expected ?? (fallbackSize > 0 ? fallbackSize : nil) else { return }
                let fraction = min(Double(received) / Double(total), 1)
                let isStep = reported.fraction.withLock { last -> Bool in
                    guard fraction - last >= 0.02 else { return false }
                    last = fraction
                    return true
                }
                if isStep { shared.emit(Update(trackID: id, state: .downloading(fraction))) }
            }
            try Task.checkCancellation()
            result = .success(())
        } catch {
            result = .failure(error)
        }

        defer { startNext() }
        guard running[id]?.token == token else {
            try? FileManager.default.removeItem(at: partial)
            return
        }
        running[id] = nil
        switch result {
        case .success:
            do {
                let entry = try install(partial, for: request)
                shared.entries.withLock { $0[id] = entry }
                shared.emit(Update(trackID: id, state: .downloaded))
            } catch {
                try? FileManager.default.removeItem(at: partial)
                fail(id, error)
            }
        case .failure(let error):
            try? FileManager.default.removeItem(at: partial)
            if error is CancellationError {
                shared.emit(Update(trackID: id, state: .notDownloaded))
            } else {
                fail(id, error)
            }
        }
    }

    private func fail(_ id: String, _ error: any Error) {
        let reason = error.localizedDescription
        failures[id] = reason
        shared.emit(Update(trackID: id, state: .failed(reason)))
    }

    private func install(_ partial: URL, for request: Request) throws -> Entry {
        let fileManager = FileManager.default
        try Self.prepare(directory)
        let name = Self.fileName(trackID: request.trackID, suffix: request.suffix)
        let target = directory.appending(path: name)
        if fileManager.fileExists(atPath: target.path) {
            try fileManager.removeItem(at: target)
        }
        try fileManager.moveItem(at: partial, to: target)
        let size = (try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? request.size
        return Entry(fileName: name, size: size)
    }

    private static func prepare(_ directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #if os(iOS)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = directory
        try? url.setResourceValues(values)
        #endif
    }

    // MARK: - File Names

    private static let nameCharacters = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"
    )

    static func fileName(trackID: String, suffix: String) -> String {
        let base = trackID.addingPercentEncoding(withAllowedCharacters: nameCharacters) ?? trackID
        let suffix = suffix.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return suffix.isEmpty ? base : "\(base).\(suffix)"
    }

    static func trackID(fileName: String) -> String? {
        let base = fileName.split(separator: ".", maxSplits: 1).first.map(String.init) ?? fileName
        guard !base.isEmpty else { return nil }
        return base.removingPercentEncoding
    }

    private static func scan(_ directory: URL) -> [String: Entry] {
        let keys: [URLResourceKey] = [.fileSizeKey, .isRegularFileKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: keys, options: .skipsHiddenFiles
        )) ?? []
        var entries: [String: Entry] = [:]
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                  let id = trackID(fileName: url.lastPathComponent) else { continue }
            entries[id] = Entry(fileName: url.lastPathComponent, size: values.fileSize ?? 0)
        }
        return entries
    }
}

