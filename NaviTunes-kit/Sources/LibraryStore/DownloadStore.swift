import Foundation
import NavidromeKit
import Synchronization

/// Original files of tracks kept on the device, so they play without a connection.
///
/// The files live in Application Support next to the mirror (the system never purges it), one
/// directory per server and user. A file is named after the track ID plus its extension and appears
/// there only once it is complete: downloads are written to a hidden directory and moved into place
/// at the end. That is why the index can be rebuilt from the directory after a restart; whatever was
/// unfinished is simply missing.
///
/// Which tracks are downloaded is answered synchronously from an index in memory, cheap enough to ask
/// for every row of a long list. Changes arrive through `updates()`.
public actor DownloadStore {
    /// What is known about a track.
    public enum State: Sendable, Hashable {
        /// Not on the device (also after cancelling or removing).
        case notDownloaded
        /// Waiting for a free slot.
        case queued
        /// Fraction from 0 to 1; `nil` while the size is unknown.
        case downloading(Double?)
        case downloaded
        /// The last attempt failed; the reason is a sentence for people.
        case failed(String)
    }

    /// A change of a track's state.
    public struct Update: Sendable, Hashable {
        public var trackID: String
        public var state: State

        public init(trackID: String, state: State) {
            self.trackID = trackID
            self.state = state
        }
    }

    /// A track to download.
    public struct Request: Sendable, Hashable {
        public var trackID: String
        /// File extension of the original, e.g. `flac`.
        public var suffix: String
        /// Expected size in bytes, for the progress while the server sends no length; `0` if unknown.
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

    /// Everything that must be readable without waiting for the actor.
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

    /// The last fraction reported for a download.
    private final class Reported: Sendable {
        let fraction = Mutex<Double>(0)
    }

    private struct Running {
        var token: Int
        var task: Task<Void, Never>
    }

    /// Directory with the finished files.
    public nonisolated let directory: URL
    private nonisolated let incoming: URL
    private nonisolated let shared: Shared
    private let client: SubsonicClient
    private let maxConcurrentDownloads: Int

    private var pending: [Request] = []
    private var running: [String: Running] = [:]
    private var failures: [String: String] = [:]
    private var nextToken = 0

    /// - Parameter maxConcurrentDownloads: At most this many files load at the same time.
    public init(client: SubsonicClient, directory: URL, maxConcurrentDownloads: Int = 2) {
        let incoming = directory.appending(path: ".incoming")
        // Unfinished downloads of an earlier run are worthless.
        try? FileManager.default.removeItem(at: incoming)
        self.client = client
        self.directory = directory
        self.incoming = incoming
        self.maxConcurrentDownloads = max(maxConcurrentDownloads, 1)
        shared = Shared(entries: DownloadStore.scan(directory))
    }

    /// Downloads in `Downloads` below the server's directory in Application Support.
    public init(client: SubsonicClient, location: LibraryLocation) {
        self.init(client: client, directory: Self.directory(for: location))
    }

    /// Where the downloads of a server live. `Library.removeData(at:)` removes them as well.
    public static func directory(for location: LibraryLocation) -> URL {
        location.supportDirectory.appending(path: "Downloads")
    }

    // MARK: - Reading Without Waiting

    /// IDs of the tracks whose file is complete on the device.
    public nonisolated var downloadedIDs: Set<String> {
        shared.entries.withLock { Set($0.keys) }
    }

    public nonisolated func isDownloaded(_ trackID: String) -> Bool {
        shared.entries.withLock { $0[trackID] != nil }
    }

    /// The local file of a downloaded track, otherwise `nil`.
    public nonisolated func localURL(for trackID: String) -> URL? {
        guard let name = shared.entries.withLock({ $0[trackID]?.fileName }) else { return nil }
        return directory.appending(path: name)
    }

    /// Space used by the downloaded files, in bytes.
    public nonisolated var totalBytes: Int {
        shared.entries.withLock { entries in entries.values.reduce(0) { $0 + $1.size } }
    }

    /// Every change from now on, until the stream is no longer iterated. Any number of observers.
    public nonisolated func updates() -> AsyncStream<Update> {
        let (stream, continuation) = AsyncStream<Update>.makeStream()
        let id = UUID()
        shared.observers.withLock { $0[id] = continuation }
        continuation.onTermination = { [shared] _ in
            _ = shared.observers.withLock { $0.removeValue(forKey: id) }
        }
        return stream
    }

    /// Tracks that are queued, loading or whose last attempt failed.
    public func transfers() -> [String: State] {
        var result: [String: State] = [:]
        for (id, reason) in failures { result[id] = .failed(reason) }
        for request in pending { result[request.trackID] = .queued }
        for id in running.keys { result[id] = .downloading(nil) }
        return result
    }

    // MARK: - Changing

    /// Queues tracks. Downloaded, queued and loading ones are skipped; failed ones are tried again.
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

    /// Stops queued and running downloads of these tracks. Finished files stay.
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

    /// Stops everything that is queued or running. Finished files stay.
    public func cancelAll() {
        cancel(Array(Set(pending.map(\.trackID)).union(running.keys).union(failures.keys)))
    }

    /// Deletes the files of these tracks and stops their downloads.
    public func remove(_ trackIDs: some Sequence<String>) {
        let ids = Array(trackIDs)
        cancel(ids)
        for id in ids {
            guard let entry = shared.entries.withLock({ $0.removeValue(forKey: id) }) else { continue }
            try? FileManager.default.removeItem(at: directory.appending(path: entry.fileName))
            shared.emit(Update(trackID: id, state: .notDownloaded))
        }
    }

    /// Deletes all files and stops all downloads.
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

    /// Removes the files and downloads of tracks that are no longer in the library.
    /// - Returns: Number of tracks removed.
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

        // Only noticeable steps are reported, so a list showing the progress doesn't redraw for every piece.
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

        // From here on nothing suspends: `cancel` sees either a running download or a finished file.
        defer { startNext() }
        guard running[id]?.token == token else {
            // Cancelled; `cancel` has already reported it.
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

    /// Moves a finished download into place.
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

    /// Creates the directory. On iPhone and iPad it is kept out of backups: the files can be downloaded again.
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

    /// Characters allowed unchanged in a file name; everything else is percent-encoded, so the ID can
    /// be read back from the name and never contains a dot or a slash.
    private static let nameCharacters = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_"
    )

    /// `<id>.<extension>`, or just the ID if the extension is unknown.
    static func fileName(trackID: String, suffix: String) -> String {
        let base = trackID.addingPercentEncoding(withAllowedCharacters: nameCharacters) ?? trackID
        let suffix = suffix.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        return suffix.isEmpty ? base : "\(base).\(suffix)"
    }

    /// The track ID a file name belongs to.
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
