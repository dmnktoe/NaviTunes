import CryptoKit
import Foundation
import NavidromeKit
import SwiftData
import Synchronization

public struct LibraryLocation: Sendable, Hashable {
    public static let schemaVersion = 3

    public let serverID: String
    public let supportDirectory: URL
    public let cachesDirectory: URL

    public init(serverID: String, supportDirectory: URL, cachesDirectory: URL) {
        self.serverID = serverID
        self.supportDirectory = supportDirectory
        self.cachesDirectory = cachesDirectory
    }

    public init(configuration: ServerConfiguration) {
        let serverID = Self.serverID(for: configuration)
        self.init(
            serverID: serverID,
            supportDirectory: URL.applicationSupportDirectory.appending(path: "yl33lyMusic/Libraries/\(serverID)"),
            cachesDirectory: URL.cachesDirectory.appending(path: "yl33lyMusic/\(serverID)")
        )
    }

    public init(configuration: ServerConfiguration, root: URL) {
        let serverID = Self.serverID(for: configuration)
        self.init(
            serverID: serverID,
            supportDirectory: root.appending(path: "Libraries/\(serverID)"),
            cachesDirectory: root.appending(path: "Caches/\(serverID)")
        )
    }

    var versionDirectory: URL { supportDirectory.appending(path: "v\(Self.schemaVersion)") }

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

public final class Library: Sendable {
    public let container: ModelContainer
    public let location: LibraryLocation

    let synchronizer: LibrarySynchronizer
    let reader: LibraryReader
    private let running = Mutex<Task<SyncSummary, any Error>?>(nil)

    static var modelTypes: [any PersistentModel.Type] {
        [LibraryTrack.self, LibraryAlbum.self, LibraryArtist.self, LibraryGenre.self, LibraryPlaylist.self, LibraryState.self]
    }

    public init(location: LibraryLocation, pageSize: Int = 500) throws {
        self.location = location
        let fileManager = FileManager.default

        if let entries = try? fileManager.contentsOfDirectory(at: location.supportDirectory, includingPropertiesForKeys: nil) {
            let current = location.versionDirectory.lastPathComponent
            for entry in entries where LibraryLocation.isMirrorDirectory(entry.lastPathComponent) && entry.lastPathComponent != current {
                try? fileManager.removeItem(at: entry)
            }
        }

        do {
            container = try Self.openContainer(at: location)
        } catch {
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
        let configuration = ModelConfiguration("yl33lyMusicLibrary", schema: schema, url: location.storeURL)
        return try ModelContainer(for: schema, configurations: [configuration])
    }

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

    public func databaseSize() -> Int {
        let keys: Set<URLResourceKey> = [.fileSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(
            at: location.versionDirectory, includingPropertiesForKeys: Array(keys)
        )) ?? []
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: keys).fileSize) ?? 0) }
    }

    public static func removeData(at location: LibraryLocation) {
        try? FileManager.default.removeItem(at: location.supportDirectory)
        try? FileManager.default.removeItem(at: location.cachesDirectory)
    }

    public var isSynchronizing: Bool {
        running.withLock { $0 != nil }
    }
}

