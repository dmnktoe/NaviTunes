import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import NavidromeKit

/// Größen, in denen Cover angefordert werden. Wenige feste Stufen halten den Cache klein.
public enum CoverSize: Sendable, Hashable, CaseIterable {
    /// Für Listenzeilen.
    case thumbnail
    /// Für das Albumraster.
    case grid
    /// Für „Now Playing“ und Detailansichten.
    case large
    /// Unverändert, wie auf dem Server gespeichert.
    case original

    /// Kantenlänge in Pixeln (schon für Retina gerechnet), `nil` für das Original.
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

/// Lädt Cover vom Server und hält sie auf der Platte und (dekodiert) im Speicher vor.
///
/// Navidrome hängt an Cover-IDs eine Prüfsumme an; ändert sich ein Cover, ändert sich die ID.
/// Deshalb verfallen Einträge nie von selbst, `prune` räumt lange nicht benutzte weg.
public actor CoverArtCache {
    private let client: SubsonicClient
    private let directory: URL
    private var inFlight: [String: Task<Data, any Error>] = [:]

    // NSCache ist laut Dokumentation threadsicher.
    private nonisolated(unsafe) let decoded = NSCache<NSString, CGImage>()

    /// Obergrenze für dekodierte Bilder im Speicher. Auf iPhone und iPad ist Arbeitsspeicher knapper.
    #if os(iOS)
    public static let defaultMemoryLimit = 64 * 1024 * 1024
    #else
    public static let defaultMemoryLimit = 256 * 1024 * 1024
    #endif

    /// - Parameter memoryLimit: Obergrenze für dekodierte Bilder im Speicher, in Bytes.
    public init(client: SubsonicClient, directory: URL, memoryLimit: Int = CoverArtCache.defaultMemoryLimit) {
        self.client = client
        self.directory = directory
        decoded.totalCostLimit = memoryLimit
    }

    public init(client: SubsonicClient, location: LibraryLocation) {
        self.init(client: client, directory: location.coversDirectory)
    }

    // MARK: - Laden

    /// Bilddaten eines Covers: von der Platte, sonst vom Server. Gleichzeitige Anfragen nach
    /// demselben Cover lösen nur einen Abruf aus.
    public func data(id: String, size: CoverSize) async throws -> Data {
        let key = Self.key(id: id, size: size)
        let file = directory.appending(path: key)

        if let data = try? Data(contentsOf: file), !data.isEmpty {
            // Zugriffszeit merken, damit `prune` zuerst wegräumt, was lange niemand angesehen hat.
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

    /// Dekodiertes Bild, fertig zum Zeichnen. Das Dekodieren läuft nicht auf dem Hauptthread.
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

    /// Bereits dekodiertes Bild, ohne zu warten. Für den ersten Zeichenvorgang einer Zelle.
    public nonisolated func cachedImage(id: String, size: CoverSize) -> CGImage? {
        decoded.object(forKey: Self.key(id: id, size: size) as NSString)
    }

    private static func decode(_ data: Data) -> CGImage? {
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, options)
    }

    // MARK: - Aufräumen

    /// Belegter Plattenplatz in Bytes.
    public func diskUsage() -> Int {
        files().reduce(0) { $0 + $1.size }
    }

    /// Löscht die am längsten nicht benutzten Cover, bis höchstens `limit` Bytes belegt sind.
    /// - Returns: Anzahl gelöschter Dateien.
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

    /// Leert Platte und Speicher.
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

    /// Dateiname: Cover-IDs enthalten Zeichen wie `:`, deshalb eine Prüfsumme statt der ID selbst.
    static func key(id: String, size: CoverSize) -> String {
        let digest = SHA256.hash(data: Data(id.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return "\(digest)-\(size.name)"
    }
}

public enum CoverArtError: Error, Sendable, Hashable {
    /// Der Server hat Daten geliefert, die kein lesbares Bild sind.
    case undecodable(id: String)
}
