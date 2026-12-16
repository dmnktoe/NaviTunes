#if os(macOS)
import AppKit
#endif
import CoreTransferable
import Foundation
import LibraryStore
import NavidromeKit
import Observation
import OSLog
import SwiftData
import UniformTypeIdentifiers

/// Tracks dragged out of a list. Each pasteboard item holds a `TrackSelection` under this type,
/// encoded as JSON, so AppKit sources and SwiftUI drop targets read the same payload.
public enum TrackDrag {
    nonisolated public static let identifier = "local.navitunes.track"
    #if os(macOS)
    public static let pasteboardType = NSPasteboard.PasteboardType(identifier)
    #endif
    nonisolated public static let contentType = UTType(exportedAs: identifier)
}

/// The songs of a drag. The song table writes one per row; a drop target joins them in order.
nonisolated public struct TrackSelection: Codable, Hashable, Sendable, Transferable {
    public var trackIDs: [String]

    public init(trackIDs: [String]) {
        self.trackIDs = trackIDs
    }

    public static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: TrackDrag.contentType)
    }

    /// The payload as `CodableRepresentation` writes it (JSON), for AppKit pasteboard writers.
    public var pasteboardData: Data? {
        try? JSONEncoder().encode(self)
    }
}

/// Playlist editing and the sidebar selection.
///
/// Changes go to the server one after another. A playlist's new order is visible immediately
/// (`pendingTracks`); if the server doesn't confirm it, the server's state applies again.
@Observable
public final class PlaylistsModel {
    /// What menus need to know about a playlist.
    public struct Summary: Hashable, Identifiable {
        public var id: String
        public var name: String
        public var isReadOnly: Bool
        public var trackIDs: [String]

        public init(id: String, name: String, isReadOnly: Bool, trackIDs: [String]) {
            self.id = id
            self.name = name
            self.isReadOnly = isReadOnly
            self.trackIDs = trackIDs
        }
    }

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Playlists")
    public static let untitled = String(localized: "Untitled")

    /// Selection in the sidebar.
    public var selection: SidebarItem? = .music {
        didSet { AppProfile.defaults.set(selection?.storageKey, forKey: SettingsKey.sidebarSelection) }
    }
    /// Playlist whose name is currently being edited in the sidebar.
    public var renaming: String?
    /// All playlists, sorted as in the sidebar. The sidebar keeps this up to date.
    public var all: [Summary] = [] {
        didSet { dropConfirmed() }
    }
    /// Message when the server rejected a change.
    public var error: String?
    /// Album or artist that “Music” should show next.
    public var reveal: BrowserSelection?
    /// Unconfirmed contents per playlist.
    public private(set) var pendingTracks: [String: [String]] = [:]

    @ObservationIgnored private let library: Library
    @ObservationIgnored private let client: SubsonicClient
    @ObservationIgnored private var tail: Task<Void, Never>?
    @ObservationIgnored private var pendingCount: [String: Int] = [:]

    public init(library: Library, client: SubsonicClient) {
        self.library = library
        self.client = client
        // Continue where the app left off. The sidebar handles a playlist that has since been deleted.
        if let stored = AppProfile.defaults.string(forKey: SettingsKey.sidebarSelection),
           let item = SidebarItem(storageKey: stored) {
            selection = item
        }
    }

    /// Playlists that can be edited (no smart ones, none owned by others).
    public var editable: [Summary] { all.filter { !$0.isReadOnly } }

    /// A playlist's contents as currently shown.
    public func tracks(of id: String) -> [String] {
        pendingTracks[id] ?? all.first { $0.id == id }?.trackIDs ?? []
    }

    // MARK: - Playlists

    /// Creates a playlist, selects it and starts editing its name right away, as in iTunes.
    public func create(trackIDs: [String] = []) {
        let name = unusedName()
        enqueue(failure: String(localized: "The playlist couldn’t be created.")) { [self] in
            let id = try await library.createPlaylist(name: name, trackIDs: trackIDs, using: client)
            Self.log.info("Created: “\(name)” with \(trackIDs.count) tracks")
            selection = .playlist(id)
            renaming = id
        }
    }

    /// Creates a playlist with a given name, for example from an imported file, and selects it.
    public func create(named name: String, trackIDs: [String]) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? unusedName() : trimmed
        enqueue(failure: String(localized: "The playlist couldn’t be created.")) { [self] in
            let id = try await library.createPlaylist(name: name, trackIDs: trackIDs, using: client)
            Self.log.info("Created from a file with \(trackIDs.count) tracks")
            selection = .playlist(id)
        }
    }

    public func rename(_ id: String, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, all.first(where: { $0.id == id })?.name != name else { return }
        enqueue(failure: String(localized: "The playlist couldn’t be renamed."), refreshing: id) { [self] in
            try await library.renamePlaylist(id: id, to: name, using: client)
            Self.log.info("Renamed to “\(name)”")
        }
    }

    public func delete(_ id: String) {
        if selection == .playlist(id) { selection = .music }
        enqueue(failure: String(localized: "The playlist couldn’t be deleted.")) { [self] in
            try await library.deletePlaylist(id: id, using: client)
            Self.log.info("Deleted: \(id, privacy: .public)")
        }
    }

    // MARK: - Tracks

    public func add(_ trackIDs: [String], to id: String) {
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
    public func setTracks(_ trackIDs: [String], for id: String) {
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
