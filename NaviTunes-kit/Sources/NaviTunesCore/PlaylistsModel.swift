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

public enum TrackDrag {
    nonisolated public static let identifier = "dev.yl33ly.NaviTunes.track"
    #if os(macOS)
    public static let pasteboardType = NSPasteboard.PasteboardType(identifier)
    #endif
    nonisolated public static let contentType = UTType(exportedAs: identifier)
}

nonisolated public struct TrackSelection: Codable, Hashable, Sendable, Transferable {
    public var trackIDs: [String]

    public init(trackIDs: [String]) {
        self.trackIDs = trackIDs
    }

    public static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: TrackDrag.contentType)
    }

    public var pasteboardData: Data? {
        try? JSONEncoder().encode(self)
    }
}

@Observable
public final class PlaylistsModel {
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

    public var selection: SidebarItem? = .music {
        didSet { AppProfile.defaults.set(selection?.storageKey, forKey: selectionKey) }
    }
    public var renaming: String?
    public var all: [Summary] = [] {
        didSet { dropConfirmed() }
    }
    public var error: String?
    public var reveal: BrowserSelection?
    public private(set) var pendingTracks: [String: [String]] = [:]

    @ObservationIgnored private let library: Library
    @ObservationIgnored private let client: SubsonicClient
    @ObservationIgnored private var tail: Task<Void, Never>?
    @ObservationIgnored private var pendingCount: [String: Int] = [:]
    @ObservationIgnored private let selectionKey: String

    public init(library: Library, client: SubsonicClient) {
        self.library = library
        self.client = client
        selectionKey = Self.selectionKey(forServer: library.location.serverID)
        if let stored = AppProfile.defaults.string(forKey: selectionKey),
           let item = SidebarItem(storageKey: stored) {
            selection = item
        }
    }

    // MARK: - Settings per Server

    static func selectionKey(forServer serverID: String) -> String {
        "\(SettingsKey.sidebarSelection).\(serverID)"
    }

    static func adoptSharedSelection(forServer serverID: String, defaults: UserDefaults) {
        let key = selectionKey(forServer: serverID)
        guard defaults.object(forKey: key) == nil,
              let shared = defaults.string(forKey: SettingsKey.sidebarSelection) else { return }
        defaults.set(shared, forKey: key)
    }

    static func removeSettings(forServer serverID: String, defaults: UserDefaults) {
        defaults.removeObject(forKey: selectionKey(forServer: serverID))
    }

    public var editable: [Summary] { all.filter { !$0.isReadOnly } }

    public func tracks(of id: String) -> [String] {
        pendingTracks[id] ?? all.first { $0.id == id }?.trackIDs ?? []
    }

    // MARK: - Playlists

    public func create(trackIDs: [String] = []) {
        let name = unusedName()
        enqueue(failure: String(localized: "The playlist couldn’t be created.")) { [self] in
            let id = try await library.createPlaylist(name: name, trackIDs: trackIDs, using: client)
            Self.log.info("Created: “\(name)” with \(trackIDs.count) tracks")
            selection = .playlist(id)
            renaming = id
        }
    }

    public func create(named name: String, trackIDs: [String]) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? unusedName() : trimmed
        enqueue(failure: String(localized: "The playlist couldn’t be created.")) { [self] in
            let id = try await library.createPlaylist(name: name, trackIDs: trackIDs, using: client)
            Self.log.info("Created from a file with \(trackIDs.count) tracks")
            selection = .playlist(id)
        }
    }

    public func rename(_ id: String, to name: String, undoManager: UndoManager? = nil) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let previous = all.first(where: { $0.id == id })?.name
        guard !name.isEmpty, previous != name else { return }
        if let undoManager, let previous {
            undoManager.registerEdit(on: self, named: String(localized: "Rename Playlist")) { model, manager in
                model.rename(id, to: previous, undoManager: manager)
            }
        }
        enqueue(failure: String(localized: "The playlist couldn’t be renamed."), refreshing: id) { [self] in
            try await library.renamePlaylist(id: id, to: name, using: client)
            Self.log.info("Renamed to “\(name)”")
        }
    }

    public func delete(_ id: String, undoManager: UndoManager? = nil) {
        if let undoManager, let playlist = all.first(where: { $0.id == id }) {
            let name = playlist.name
            let trackIDs = tracks(of: id)
            undoManager.registerEdit(on: self, named: String(localized: "Delete Playlist")) { model, manager in
                model.recreate(named: name, trackIDs: trackIDs, undoManager: manager)
            }
        }
        if selection == .playlist(id) { selection = .music }
        enqueue(failure: String(localized: "The playlist couldn’t be deleted.")) { [self] in
            try await library.deletePlaylist(id: id, using: client)
            Self.log.info("Deleted: \(id, privacy: .public)")
        }
    }

    private func recreate(named name: String, trackIDs: [String], undoManager: UndoManager) {
        let created = CreatedPlaylist()
        undoManager.registerEdit(on: self, named: String(localized: "Delete Playlist")) { model, manager in
            if let id = created.id { model.delete(id, undoManager: manager) }
        }
        enqueue(failure: String(localized: "The playlist couldn’t be created.")) { [self] in
            let id = try await library.createPlaylist(name: name, trackIDs: trackIDs, using: client)
            Self.log.info("Created again with \(trackIDs.count) tracks")
            created.id = id
            selection = .playlist(id)
        }
    }

    // MARK: - Tracks

    public func add(_ trackIDs: [String], to id: String, undoManager: UndoManager? = nil) {
        guard !trackIDs.isEmpty else { return }
        if let undoManager {
            registerUndo(restoring: tracks(of: id), for: id, named: String(localized: "Add to Playlist"), with: undoManager)
        }
        show(tracks(of: id) + trackIDs, for: id)
        var result: [String]?
        enqueue(failure: String(localized: "The songs couldn’t be added."), refreshing: id) { [self] in
            result = try await library.addToPlaylist(id: id, trackIDs: trackIDs, using: client)
            Self.log.info("\(trackIDs.count) tracks added")
        } finally: { [self] in confirm(id, result: result) }
    }

    public func setTracks(_ trackIDs: [String], for id: String, undoManager: UndoManager? = nil) {
        setTracks(trackIDs, for: id, undoManager: undoManager, actionName: nil)
    }

    private func setTracks(_ trackIDs: [String], for id: String, undoManager: UndoManager?, actionName: String?) {
        let base = tracks(of: id)
        guard trackIDs != base else { return }
        if let undoManager {
            let name = actionName ?? Self.actionName(replacing: base, with: trackIDs)
            registerUndo(restoring: base, for: id, named: name, with: undoManager)
        }
        show(trackIDs, for: id)
        var result: [String]?
        enqueue(failure: String(localized: "The playlist couldn’t be changed."), refreshing: id) { [self] in
            result = try await library.setPlaylistTracks(id: id, trackIDs: trackIDs, basedOn: base, using: client)
            Self.log.info("Contents replaced: \(trackIDs.count) tracks")
        } finally: { [self] in confirm(id, result: result) }
    }

    private func registerUndo(restoring contents: [String], for id: String, named name: String, with undoManager: UndoManager) {
        undoManager.registerEdit(on: self, named: name) { model, manager in
            model.setTracks(contents, for: id, undoManager: manager, actionName: name)
        }
    }

    private static func actionName(replacing old: [String], with new: [String]) -> String {
        if old.count == new.count, old.sorted() == new.sorted() {
            return String(localized: "Reorder Playlist")
        }
        return new.count < old.count ? String(localized: "Remove from Playlist") : String(localized: "Change Playlist")
    }

    // MARK: - Processing

    private func show(_ trackIDs: [String], for id: String) {
        pendingTracks[id] = trackIDs
        pendingCount[id, default: 0] += 1
    }

    private func confirm(_ id: String, result: [String]?) {
        let left = (pendingCount[id] ?? 1) - 1
        pendingCount[id] = left > 0 ? left : nil
        guard left <= 0 else { return }
        guard let result else {
            pendingTracks[id] = nil
            return
        }
        pendingTracks[id] = result
        dropConfirmed()
    }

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
                if let id { try? await library.refreshPlaylist(id: id, using: client) }
                self.error = failure + " " + error.localizedDescription
            }
            done()
        }
    }

    private func unusedName() -> String {
        let taken = Set(all.map(\.name))
        if !taken.contains(Self.untitled) { return Self.untitled }
        var number = 2
        while taken.contains("\(Self.untitled) \(number)") { number += 1 }
        return "\(Self.untitled) \(number)"
    }
}

private final class CreatedPlaylist {
    var id: String?
}

