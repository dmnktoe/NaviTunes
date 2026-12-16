import CryptoKit
import Foundation
import NavidromeKit
import SwiftData
import Synchronization

/// Where a server's data lives on disk.
///
/// Each server (address plus user) gets its own directories, so libraries never mix.
public struct LibraryLocation: Sendable, Hashable {
    /// Incremented when the data model changes. The mirror is only a cache:
    /// on a new version it is discarded and reloaded instead of migrated.
    public static let schemaVersion = 2

    /// Stable identifier derived from server address and user.
    public let serverID: String
    /// Directory for the database (Application Support).
    public let supportDirectory: URL
    /// Directory for recoverable data such as covers (Caches).
    public let cachesDirectory: URL

    public init(serverID: String, supportDirectory: URL, cachesDirectory: URL) {
        self.serverID = serverID
        self.supportDirectory = supportDirectory
        self.cachesDirectory = cachesDirectory
    }

    /// Default locations under `~/Library/Application Support/NaviTunes` and `~/Library/Caches/NaviTunes`.
    public init(configuration: ServerConfiguration) {
        let serverID = Self.serverID(for: configuration)
        self.init(
            serverID: serverID,
            supportDirectory: URL.applicationSupportDirectory.appending(path: "NaviTunes/Libraries/\(serverID)"),
            cachesDirectory: URL.cachesDirectory.appending(path: "NaviTunes/\(serverID)")
        )
    }

    /// Everything under a directory of your choice, e.g. for tests.
    public init(configuration: ServerConfiguration, root: URL) {
        let serverID = Self.serverID(for: configuration)
        self.init(
            serverID: serverID,
            supportDirectory: root.appending(path: "Libraries/\(serverID)"),
            cachesDirectory: root.appending(path: "Caches/\(serverID)")
        )
    }

    var versionDirectory: URL { supportDirectory.appending(path: "v\(Self.schemaVersion)") }

    /// `true` for the directories that hold a mirror: `v1`, `v2` …
    static func isMirrorDirectory(_ name: String) -> Bool {
        name.count > 1 && name.hasPrefix("v") && name.dropFirst().allSatisfy(\.isASCII) && name.dropFirst().allSatisfy(\.isNumber)
    }
    public var storeURL: URL { versionDirectory.appending(path: "library.store") }
    public var coversDirectory: URL { cachesDirectory.appending(path: "Covers") }

    public static func serverID(for configuration: ServerConfiguration) -> String {
        let user: String
        switch configuration.credentials {
        case .password(let username, _): user = username
        case .apiKey(let key): user = "key:" + hash(key)
        }
        return hash(configuration.baseURL.absoluteString.lowercased() + "|" + user)
    }

    private static func hash(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }
}

/// The local mirror of a server's library.
///
/// The UI reads through `container` (e.g. with `@Query`); only `synchronize` writes.
public final class Library: Sendable {
    public let container: ModelContainer
    public let location: LibraryLocation

    let synchronizer: LibrarySynchronizer
    let reader: LibraryReader
    private let running = Mutex<Task<SyncSummary, any Error>?>(nil)

    static var modelTypes: [any PersistentModel.Type] {
        [LibraryTrack.self, LibraryAlbum.self, LibraryArtist.self, LibraryGenre.self, LibraryPlaylist.self, LibraryState.self]
    }

    /// Opens the mirror or creates it.
    /// - Parameter pageSize: Entries per request during a sync. Navidrome returns at most 500.
    public init(location: LibraryLocation, pageSize: Int = 500) throws {
        self.location = location
        let fileManager = FileManager.default

        // Mirrors of older schema versions are worthless: remove them. Everything else in this directory
        // (downloads, local playlists, queued scrobbles) is not part of the mirror and stays.
        if let entries = try? fileManager.contentsOfDirectory(at: location.supportDirectory, includingPropertiesForKeys: nil) {
            let current = location.versionDirectory.lastPathComponent
            for entry in entries where LibraryLocation.isMirrorDirectory(entry.lastPathComponent) && entry.lastPathComponent != current {
                try? fileManager.removeItem(at: entry)
            }
        }

        do {
            container = try Self.openContainer(at: location)
        } catch {
            // Damaged database: discard it and create a new one; the server holds the truth.
            try? fileManager.removeItem(at: location.versionDirectory)
            container = try Self.openContainer(at: location)
        }
        synchronizer = LibrarySynchronizer(container: container, pageSize: pageSize)
        reader = LibraryReader(container: container)
    }

    public convenience init(configuration: ServerConfiguration) throws {
        try self.init(location: LibraryLocation(configuration: configuration))
    }

    private static func openContainer(at location: LibraryLocation) throws -> ModelContainer {
        try FileManager.default.createDirectory(at: location.versionDirectory, withIntermediateDirectories: true)
        let schema = Schema(modelTypes)
        let configuration = ModelConfiguration("NaviTunesLibrary", schema: schema, url: location.storeURL)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    /// Syncs the mirror with the server.
    ///
    /// If a sync is already running, no second one starts: the call waits for the running one
    /// and returns its result. If the waiting task is cancelled, the sync is cancelled too.
    @discardableResult
    public func synchronize(
        using client: SubsonicClient,
        mode: SyncMode = .automatic,
        progress: SyncProgressHandler? = nil
    ) async throws -> SyncSummary {
        let task = running.withLock { current -> Task<SyncSummary, any Error> in
            if let current { return current }
            let task = Task { [synchronizer] in
                try await synchronizer.run(client: client, mode: mode, progress: progress)
            }
            current = task
            return task
        }
        defer {
            running.withLock { current in
                if current == task { current = nil }
            }
        }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// Size of the database on disk in bytes.
    public func databaseSize() -> Int {
        let keys: Set<URLResourceKey> = [.fileSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(
            at: location.versionDirectory, includingPropertiesForKeys: Array(keys)
        )) ?? []
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: keys).fileSize) ?? 0) }
    }

    /// Deletes a server's database and covers from disk.
    /// Nobody should be using a `Library` for this location any more before calling this.
    public static func removeData(at location: LibraryLocation) {
        try? FileManager.default.removeItem(at: location.supportDirectory)
        try? FileManager.default.removeItem(at: location.cachesDirectory)
    }

    /// `true` while a sync is running.
    public var isSynchronizing: Bool {
        running.withLock { $0 != nil }
    }
}
