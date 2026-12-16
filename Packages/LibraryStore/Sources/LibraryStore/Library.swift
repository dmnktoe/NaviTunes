import CryptoKit
import Foundation
import NavidromeKit
import SwiftData
import Synchronization

/// Wo die Daten eines Servers auf der Platte liegen.
///
/// Jeder Server (Adresse plus Benutzer) bekommt eigene Ordner, damit sich Mediatheken nie mischen.
public struct LibraryLocation: Sendable, Hashable {
    /// Wird erhöht, wenn sich das Datenmodell ändert. Der Spiegel ist nur ein Cache:
    /// Bei einer neuen Version wird er verworfen und neu geladen, statt migriert.
    public static let schemaVersion = 2

    /// Stabile Kennung aus Server-Adresse und Benutzer.
    public let serverID: String
    /// Ordner für die Datenbank (Application Support).
    public let supportDirectory: URL
    /// Ordner für wiederbeschaffbare Daten wie Cover (Caches).
    public let cachesDirectory: URL

    public init(serverID: String, supportDirectory: URL, cachesDirectory: URL) {
        self.serverID = serverID
        self.supportDirectory = supportDirectory
        self.cachesDirectory = cachesDirectory
    }

    /// Standardorte unter `~/Library/Application Support/NaviTunes` und `~/Library/Caches/NaviTunes`.
    public init(configuration: ServerConfiguration) {
        let serverID = Self.serverID(for: configuration)
        self.init(
            serverID: serverID,
            supportDirectory: URL.applicationSupportDirectory.appending(path: "NaviTunes/Libraries/\(serverID)"),
            cachesDirectory: URL.cachesDirectory.appending(path: "NaviTunes/\(serverID)")
        )
    }

    /// Alles unter einem frei gewählten Ordner, z. B. für Tests.
    public init(configuration: ServerConfiguration, root: URL) {
        let serverID = Self.serverID(for: configuration)
        self.init(
            serverID: serverID,
            supportDirectory: root.appending(path: "Libraries/\(serverID)"),
            cachesDirectory: root.appending(path: "Caches/\(serverID)")
        )
    }

    var versionDirectory: URL { supportDirectory.appending(path: "v\(Self.schemaVersion)") }

    /// `true` für die Ordner, in denen ein Spiegel liegt: `v1`, `v2` …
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

/// Der lokale Spiegel der Mediathek eines Servers.
///
/// Die Oberfläche liest über `container` (z. B. mit `@Query`), geschrieben wird nur durch `synchronize`.
public final class Library: Sendable {
    public let container: ModelContainer
    public let location: LibraryLocation

    let synchronizer: LibrarySynchronizer
    let reader: LibraryReader
    private let running = Mutex<Task<SyncSummary, any Error>?>(nil)

    static var modelTypes: [any PersistentModel.Type] {
        [LibraryTrack.self, LibraryAlbum.self, LibraryArtist.self, LibraryGenre.self, LibraryPlaylist.self, LibraryState.self]
    }

    /// Öffnet den Spiegel oder legt ihn an.
    /// - Parameter pageSize: Einträge pro Anfrage beim Abgleich. Navidrome liefert höchstens 500.
    public init(location: LibraryLocation, pageSize: Int = 500) throws {
        self.location = location
        let fileManager = FileManager.default

        // Spiegel älterer Schema-Versionen sind wertlos: weg damit. Alles andere in diesem Ordner
        // (Downloads, eigene Listen, aufgestaute Meldungen) gehört nicht zum Spiegel und bleibt.
        if let entries = try? fileManager.contentsOfDirectory(at: location.supportDirectory, includingPropertiesForKeys: nil) {
            let current = location.versionDirectory.lastPathComponent
            for entry in entries where LibraryLocation.isMirrorDirectory(entry.lastPathComponent) && entry.lastPathComponent != current {
                try? fileManager.removeItem(at: entry)
            }
        }

        do {
            container = try Self.openContainer(at: location)
        } catch {
            // Beschädigte Datenbank: verwerfen und neu anlegen, der Server hat die Wahrheit.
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

    /// Gleicht den Spiegel mit dem Server ab.
    ///
    /// Läuft bereits ein Abgleich, wird kein zweiter gestartet: Der Aufruf wartet auf den laufenden
    /// und liefert dessen Ergebnis. Wird der wartende Task abgebrochen, bricht auch der Abgleich ab.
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

    /// Größe der Datenbank auf der Platte in Bytes.
    public func databaseSize() -> Int {
        let keys: Set<URLResourceKey> = [.fileSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(
            at: location.versionDirectory, includingPropertiesForKeys: Array(keys)
        )) ?? []
        return files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: keys).fileSize) ?? 0) }
    }

    /// Löscht Datenbank und Cover eines Servers von der Platte.
    /// Vorher sollte niemand mehr eine `Library` für diesen Ort benutzen.
    public static func removeData(at location: LibraryLocation) {
        try? FileManager.default.removeItem(at: location.supportDirectory)
        try? FileManager.default.removeItem(at: location.cachesDirectory)
    }

    /// `true`, solange ein Abgleich läuft.
    public var isSynchronizing: Bool {
        running.withLock { $0 != nil }
    }
}
