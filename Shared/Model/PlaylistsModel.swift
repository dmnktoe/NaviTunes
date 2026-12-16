#if os(macOS)
import AppKit
#endif
import LibraryStore
import NavidromeKit
import Observation
import OSLog
import SwiftData
import UniformTypeIdentifiers

/// Titel, die aus einer Liste gezogen werden. Auf der Zwischenablage liegt nur die Kennung;
/// welche Titel es sind, steht in `PlaylistsModel.draggedTrackIDs`.
enum TrackDrag {
    static let identifier = "local.navitunes.track"
    #if os(macOS)
    static let pasteboardType = NSPasteboard.PasteboardType(identifier)
    #endif
    static let contentType = UTType(exportedAs: identifier)
}

/// Wiedergabelisten bearbeiten und die Auswahl in der Seitenleiste.
///
/// Änderungen laufen der Reihe nach zum Server. Die neue Reihenfolge einer Liste ist sofort zu sehen
/// (`pendingTracks`); bestätigt der Server sie nicht, gilt wieder sein Stand.
@Observable
final class PlaylistsModel {
    /// Was Menüs von einer Liste wissen müssen.
    struct Summary: Hashable, Identifiable {
        var id: String
        var name: String
        var isReadOnly: Bool
        var trackIDs: [String]
    }

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Wiedergabelisten")
    static let untitled = "Ohne Titel"

    /// Auswahl in der Seitenleiste.
    var selection: SidebarItem? = .music {
        didSet { AppProfile.defaults.set(selection?.storageKey, forKey: SettingsKey.sidebarSelection) }
    }
    /// Liste, deren Name gerade in der Seitenleiste bearbeitet wird.
    var renaming: String?
    /// Alle Listen, sortiert wie in der Seitenleiste. Die Seitenleiste hält das aktuell.
    var all: [Summary] = [] {
        didSet { dropConfirmed() }
    }
    /// Meldung, wenn der Server eine Änderung abgelehnt hat.
    var error: String?
    /// Album oder Interpret, den „Musik“ als Nächstes zeigen soll.
    var reveal: BrowserSelection?
    /// Titel, die gerade gezogen werden.
    var draggedTrackIDs: [String] = []
    /// Noch nicht bestätigter Inhalt je Liste.
    private(set) var pendingTracks: [String: [String]] = [:]

    @ObservationIgnored private let library: Library
    @ObservationIgnored private let client: SubsonicClient
    @ObservationIgnored private var tail: Task<Void, Never>?
    @ObservationIgnored private var pendingCount: [String: Int] = [:]

    init(library: Library, client: SubsonicClient) {
        self.library = library
        self.client = client
        // Dort weitermachen, wo die App zuletzt stand. Eine inzwischen gelöschte Liste fängt die Seitenleiste ab.
        if let stored = AppProfile.defaults.string(forKey: SettingsKey.sidebarSelection),
           let item = SidebarItem(storageKey: stored) {
            selection = item
        }
    }

    /// Listen, die sich bearbeiten lassen (keine intelligenten, keine fremden).
    var editable: [Summary] { all.filter { !$0.isReadOnly } }

    /// Der Inhalt einer Liste, wie er gerade zu sehen ist.
    func tracks(of id: String) -> [String] {
        pendingTracks[id] ?? all.first { $0.id == id }?.trackIDs ?? []
    }

    // MARK: - Listen

    /// Legt eine Liste an, wählt sie aus und lässt gleich ihren Namen bearbeiten, wie in iTunes.
    func create(trackIDs: [String] = []) {
        let name = unusedName()
        enqueue(failure: "Die Wiedergabeliste konnte nicht angelegt werden.") { [self] in
            let id = try await library.createPlaylist(name: name, trackIDs: trackIDs, using: client)
            Self.log.info("Angelegt: „\(name, privacy: .public)“ mit \(trackIDs.count) Titeln")
            selection = .playlist(id)
            renaming = id
        }
    }

    func rename(_ id: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, all.first(where: { $0.id == id })?.name != name else { return }
        enqueue(failure: "Die Wiedergabeliste konnte nicht umbenannt werden.", refreshing: id) { [self] in
            try await library.renamePlaylist(id: id, to: name, using: client)
            Self.log.info("Umbenannt in „\(name, privacy: .public)“")
        }
    }

    func delete(_ id: String) {
        if selection == .playlist(id) { selection = .music }
        enqueue(failure: "Die Wiedergabeliste konnte nicht gelöscht werden.") { [self] in
            try await library.deletePlaylist(id: id, using: client)
            Self.log.info("Gelöscht: \(id, privacy: .public)")
        }
    }

    // MARK: - Titel

    func add(_ trackIDs: [String], to id: String) {
        guard !trackIDs.isEmpty else { return }
        show(tracks(of: id) + trackIDs, for: id)
        var result: [String]?
        enqueue(failure: "Die Titel konnten nicht hinzugefügt werden.", refreshing: id) { [self] in
            result = try await library.addToPlaylist(id: id, trackIDs: trackIDs, using: client)
            Self.log.info("\(trackIDs.count) Titel hinzugefügt")
        } finally: { [self] in confirm(id, result: result) }
    }

    /// Ersetzt den Inhalt einer Liste: nach dem Umsortieren und nach dem Entfernen.
    ///
    /// Die Änderung bezieht sich auf den Inhalt, der gerade zu sehen ist. Hat ein anderes Gerät die Liste
    /// inzwischen geändert, wird sie auf dessen Stand übertragen, statt ihn zu überschreiben.
    func setTracks(_ trackIDs: [String], for id: String) {
        let base = tracks(of: id)
        guard trackIDs != base else { return }
        show(trackIDs, for: id)
        var result: [String]?
        enqueue(failure: "Die Wiedergabeliste konnte nicht geändert werden.", refreshing: id) { [self] in
            result = try await library.setPlaylistTracks(id: id, trackIDs: trackIDs, basedOn: base, using: client)
            Self.log.info("Inhalt ersetzt: \(trackIDs.count) Titel")
        } finally: { [self] in confirm(id, result: result) }
    }

    // MARK: - Ablauf

    private func show(_ trackIDs: [String], for id: String) {
        pendingTracks[id] = trackIDs
        pendingCount[id, default: 0] += 1
    }

    /// Eine Änderung ist durch.
    /// - Parameter result: der Inhalt, den der Server danach hat; `nil`, wenn sie scheiterte.
    private func confirm(_ id: String, result: [String]?) {
        let left = (pendingCount[id] ?? 1) - 1
        pendingCount[id] = left > 0 ? left : nil
        guard left <= 0 else { return }
        guard let result else {
            // Gescheitert: Der Spiegel hat den Stand des Servers schon geholt.
            pendingTracks[id] = nil
            return
        }
        // Der Spiegel meldet seinen neuen Stand erst einen Augenblick später (über `all`). Bis dahin zeigt
        // die Liste, was der Server bestätigt hat; `dropConfirmed` räumt auf, sobald beide übereinstimmen.
        pendingTracks[id] = result
        dropConfirmed()
    }

    /// Vergisst bestätigte Inhalte, sobald der Spiegel sie ebenfalls zeigt (oder die Liste weg ist).
    private func dropConfirmed() {
        for (id, shown) in pendingTracks where pendingCount[id] == nil {
            let mirrored = all.first { $0.id == id }?.trackIDs
            if mirrored == nil || mirrored == shown { pendingTracks[id] = nil }
        }
    }

    private func enqueue(
        failure: String,
        refreshing id: String? = nil,
        _ work: @escaping () async throws -> Void,
        finally done: @escaping () -> Void = {}
    ) {
        let previous = tail
        tail = Task { [self] in
            await previous?.value
            do {
                try await work()
            } catch {
                Self.log.error("Ändern fehlgeschlagen: \(String(describing: error), privacy: .public)")
                // Was der Server wirklich hat, zählt.
                if let id { try? await library.refreshPlaylist(id: id, using: client) }
                self.error = failure + " " + error.localizedDescription
            }
            done()
        }
    }

    /// „Ohne Titel“, „Ohne Titel 2“ …
    private func unusedName() -> String {
        let taken = Set(all.map(\.name))
        if !taken.contains(Self.untitled) { return Self.untitled }
        var number = 2
        while taken.contains("\(Self.untitled) \(number)") { number += 1 }
        return "\(Self.untitled) \(number)"
    }
}
