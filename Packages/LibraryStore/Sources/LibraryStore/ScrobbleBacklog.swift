import Foundation
import NavidromeKit

/// Gehörte Titel, die der Server noch nicht kennt.
///
/// Jede Wiedergabe kommt zuerst hier hinein und wird dann gemeldet, die älteste zuerst. Ist der Server
/// nicht erreichbar, bleibt sie liegen (auch über einen Neustart hinweg) und geht beim nächsten Versuch
/// mit ihrer ursprünglichen Uhrzeit hinaus.
public actor ScrobbleBacklog {
    public struct Entry: Codable, Sendable, Hashable {
        public var trackID: String
        public var playedAt: Date

        public init(trackID: String, playedAt: Date) {
            self.trackID = trackID
            self.playedAt = playedAt
        }
    }

    /// Mehr hebt die App nicht auf; die ältesten fallen dann weg.
    public static let capacity = 5000

    private let fileURL: URL
    private var entries: [Entry]
    private var isSending = false

    /// Die Datei liegt neben dem Spiegel des Servers.
    public init(location: LibraryLocation) {
        self.init(fileURL: location.supportDirectory.appending(path: "scrobbles.json"))
    }

    public init(fileURL: URL) {
        self.fileURL = fileURL
        entries = (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? []
    }

    /// Was noch nicht gemeldet ist, älteste zuerst.
    public var pending: [Entry] { entries }

    /// Merkt sich die Wiedergabe und versucht, alles Aufgestaute zu melden.
    /// - Returns: `true`, wenn danach nichts mehr aussteht.
    @discardableResult
    public func submit(trackID: String, playedAt: Date, using client: SubsonicClient) async -> Bool {
        entries.append(Entry(trackID: trackID, playedAt: playedAt))
        if entries.count > Self.capacity { entries.removeFirst(entries.count - Self.capacity) }
        save()
        return await flush(using: client)
    }

    /// Meldet alles Aufgestaute. Beim ersten Verbindungsfehler ist Schluss; der Rest bleibt liegen.
    /// - Returns: `true`, wenn danach nichts mehr aussteht.
    @discardableResult
    public func flush(using client: SubsonicClient) async -> Bool {
        // Läuft schon ein Durchgang, nimmt der die neuen Einträge mit.
        guard !isSending else { return false }
        isSending = true
        defer { isSending = false }

        while let entry = entries.first {
            do {
                try await client.scrobble(songID: entry.trackID, at: entry.playedAt, submission: true)
            } catch let error as NavidromeError {
                // Nicht erreichbar oder nicht angemeldet: später noch einmal. Alles andere (den Titel gibt
                // es nicht mehr) wird auch beim nächsten Mal nichts.
                if error.isConnectivityProblem || error.isAuthenticationFailure { return false }
            } catch {
                return false
            }
            // Währenddessen kann hinten etwas dazugekommen sein; vorn steht noch derselbe Eintrag.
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
            // Dann gilt, was im Arbeitsspeicher steht; beim nächsten Speichern ein neuer Versuch.
        }
    }
}
