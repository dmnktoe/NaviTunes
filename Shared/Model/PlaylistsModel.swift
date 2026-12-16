#if os(macOS)
import AppKit
#endif
import LibraryStore
import NavidromeKit
import Observation
import OSLog
import SwiftData
import UniformTypeIdentifiers

/// Tracks dragged out of a list. The pasteboard only holds the identifier; which tracks they are
/// is stored in `PlaylistsModel.draggedTrackIDs`.
enum TrackDrag {
    static let identifier = "local.navitunes.track"
    #if os(macOS)
    static let pasteboardType = NSPasteboard.PasteboardType(identifier)
    #endif
    static let contentType = UTType(exportedAs: identifier)
}

/// Playlist editing and the sidebar selection.
///
/// Changes go to the server one after another. A playlist's new order is visible immediately
/// (`pendingTracks`); if the server doesn't confirm it, the server's state applies again.
@Observable
final class PlaylistsModel {
    /// What menus need to know about a playlist.
    struct Summary: Hashable, Identifiable {
        var id: String
        var name: String
        var isReadOnly: Bool
        var trackIDs: [String]
    }

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Playlists")
    static let untitled = String(localized: "Untitled")

    /// Selection in the sidebar.
    var selection: SidebarItem? = .music {
        didSet { AppProfile.defaults.set(selection?.storageKey, forKey: SettingsKey.sidebarSelection) }
    }
    /// Playlist whose name is currently being edited in the sidebar.
    var renaming: String?
    /// All playlists, sorted as in the sidebar. The sidebar keeps this up to date.
    var all: [Summary] = [] {
        didSet { dropConfirmed() }
    }
    /// Message when the server rejected a change.
    var error: String?
    /// Album or artist that “Music” should show next.
    var reveal: BrowserSelection?
    /// Tracks currently being dragged.
    var draggedTrackIDs: [String] = []
    /// Unconfirmed contents per playlist.
    private(set) var pendingTracks: [String: [String]] = [:]

    @ObservationIgnored private let library: Library
    @ObservationIgnored private let client: SubsonicClient
    @ObservationIgnored private var tail: Task<Void, Never>?
    @ObservationIgnored private var pendingCount: [String: Int] = [:]

    init(library: Library, client: SubsonicClient) {
        self.library = library
        self.client = client
        // Continue where the app left off. The sidebar handles a playlist that has since been deleted.
        if let stored = AppProfile.defaults.string(forKey: SettingsKey.sidebarSelection),
           let item = SidebarItem(storageKey: stored) {
            selection = item
        }
    }

    /// Playlists that can be edited (no smart ones, none owned by others).
    var editable: [Summary] { all.filter { !$0.isReadOnly } }

    /// A playlist's contents as currently shown.
    func tracks(of id: String) -> [String] {
        pendingTracks[id] ?? all.first { $0.id == id }?.trackIDs ?? []
    }

    // MARK: - Playlists

    /// Creates a playlist, selects it and starts editing its name right away, as in iTunes.
    func create(trackIDs: [String] = []) {
        let name = unusedName()
        enqueue(failure: String(localized: "The playlist couldn’t be created.")) { [self] in
            let id = try await library.createPlaylist(name: name, trackIDs: trackIDs, using: client)
            Self.log.info("Created: “\(name)” with \(trackIDs.count) tracks")
            selection = .playlist(id)
            renaming = id
        }
    }

    func rename(_ id: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, all.first(where: { $0.id == id })?.name != name else { return }
        enqueue(failure: String(localized: "The playlist couldn’t be renamed."), refreshing: id) { [self] in
            try await library.renamePlaylist(id: id, to: name, using: client)
            Self.log.info("Renamed to “\(name)”")
        }
    }

    func delete(_ id: String) {
        if selection == .playlist(id) { selection = .music }
        enqueue(failure: String(localized: "The playlist couldn’t be deleted.")) { [self] in
            try await library.deletePlaylist(id: id, using: client)
            Self.log.info("Deleted: \(id, privacy: .public)")
        }
    }

    // MARK: - Tracks

    func add(_ trackIDs: [String], to id: String) {
        guard !trackIDs.isEmpty else { return }
        show(tracks(of: id) + trackIDs, for: id)
        var result: [String]?
        enqueue(failure: String(localized: "The songs couldn’t be added."), refreshing: id) { [self] in
            result = try await library.addToPlaylist(id: id, trackIDs: trackIDs, using: client)
            Self.log.info("\(trackIDs.count) tracks added")
        } finally: { [self] in confirm(id, result: result) }
    }

    /// Replaces a playlist's contents: after reordering and after removing.
    ///
    /// The change refers to the contents currently shown. If another device has changed the playlist
    /// in the meantime, the change is carried over to that state instead of overwriting it.
    func setTracks(_ trackIDs: [String], for id: String) {
        let base = tracks(of: id)
        guard trackIDs != base else { return }
        show(trackIDs, for: id)
        var result: [String]?
        enqueue(failure: String(localized: "The playlist couldn’t be changed."), refreshing: id) { [self] in
            result = try await library.setPlaylistTracks(id: id, trackIDs: trackIDs, basedOn: base, using: client)
            Self.log.info("Contents replaced: \(trackIDs.count) tracks")
        } finally: { [self] in confirm(id, result: result) }
    }

    // MARK: - Processing

    private func show(_ trackIDs: [String], for id: String) {
        pendingTracks[id] = trackIDs
        pendingCount[id, default: 0] += 1
    }

    /// A change is through.
    /// - Parameter result: the contents the server has afterwards; `nil` if it failed.
    private func confirm(_ id: String, result: [String]?) {
        let left = (pendingCount[id] ?? 1) - 1
        pendingCount[id] = left > 0 ? left : nil
        guard left <= 0 else { return }
        guard let result else {
            // Failed: the mirror has already fetched the server's state.
            pendingTracks[id] = nil
            return
        }
        // The mirror reports its new state only a moment later (via `all`). Until then the playlist shows
        // what the server confirmed; `dropConfirmed` cleans up as soon as both match.
        pendingTracks[id] = result
        dropConfirmed()
    }

    /// Forgets confirmed contents as soon as the mirror shows them too (or the playlist is gone).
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
                Self.log.error("Edit failed: \(String(describing: error), privacy: .public)")
                // What the server really has is what counts.
                if let id { try? await library.refreshPlaylist(id: id, using: client) }
                self.error = failure + " " + error.localizedDescription
            }
            done()
        }
    }

    /// “Untitled”, “Untitled 2”, …
    private func unusedName() -> String {
        let taken = Set(all.map(\.name))
        if !taken.contains(Self.untitled) { return Self.untitled }
        var number = 2
        while taken.contains("\(Self.untitled) \(number)") { number += 1 }
        return "\(Self.untitled) \(number)"
    }
}
