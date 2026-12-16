import Foundation
import NavidromeKit
import SwiftData

// Editing playlists. As with ratings, every change goes to the server first; afterwards the mirror
// fetches the playlist's state from there, so duration, track count and modification date are correct too.

extension Library {
    /// Creates a playlist and returns its ID.
    @discardableResult
    public func createPlaylist(name: String, trackIDs: [String] = [], using client: SubsonicClient) async throws -> String {
        let detail = try await client.createPlaylist(name: name, songIDs: trackIDs)
        try await synchronizer.storePlaylist(detail)
        return detail.playlist.id
    }

    public func renamePlaylist(id: String, to name: String, using client: SubsonicClient) async throws {
        try await client.updatePlaylist(id: id, name: name)
        try await refreshPlaylist(id: id, using: client)
    }

    public func deletePlaylist(id: String, using client: SubsonicClient) async throws {
        try await client.deletePlaylist(id: id)
        try await synchronizer.removePlaylist(id: id)
    }

    /// Appends tracks to the end of the playlist. The same track may appear more than once.
    /// - Returns: The playlist's contents afterwards; `nil` if there was nothing to add.
    @discardableResult
    public func addToPlaylist(id: String, trackIDs: [String], using client: SubsonicClient) async throws -> [String]? {
        guard !trackIDs.isEmpty else { return nil }
        try await client.updatePlaylist(id: id, addingSongIDs: trackIDs)
        return try await refreshPlaylist(id: id, using: client)
    }

    /// Removes the tracks at these positions of the playlist (counted from 0).
    public func removeFromPlaylist(id: String, indexes: [Int], using client: SubsonicClient) async throws {
        guard !indexes.isEmpty else { return }
        try await client.updatePlaylist(id: id, removingIndexes: indexes.sorted())
        try await refreshPlaylist(id: id, using: client)
    }

    /// Replaces the contents of the playlist, for example after reordering.
    ///
    /// With `base`, the change is carried over to the state the server has right now: whatever another
    /// device added or removed there in the meantime stays that way (`PlaylistOrder.rebasing`).
    /// - Parameter base: The contents the change started from; `nil` replaces without checking.
    /// - Returns: The playlist's contents afterwards.
    @discardableResult
    public func setPlaylistTracks(
        id: String, trackIDs: [String], basedOn base: [String]? = nil, using client: SubsonicClient
    ) async throws -> [String] {
        var target = trackIDs
        if let base {
            let fresh = try await client.playlist(id: id)
            let current = fresh.songs.map(\.id)
            target = PlaylistOrder.rebasing(trackIDs, from: base, onto: current)
            if target == current {
                try await synchronizer.storePlaylist(fresh)
                return current
            }
        }
        let detail = try await client.replacePlaylistSongs(id: id, songIDs: target)
        try await synchronizer.storePlaylist(detail)
        return detail.songs.map(\.id)
    }

    /// Fetches the state of a playlist from the server into the mirror.
    /// - Returns: The playlist's contents.
    @discardableResult
    public func refreshPlaylist(id: String, using client: SubsonicClient) async throws -> [String] {
        let detail = try await client.playlist(id: id)
        try await synchronizer.storePlaylist(detail)
        return detail.songs.map(\.id)
    }
}

extension LibrarySynchronizer {
    func storePlaylist(_ detail: PlaylistDetail) throws {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let id = detail.playlist.id
        if let row = try context.fetch(FetchDescriptor<LibraryPlaylist>(predicate: #Predicate { $0.id == id })).first {
            row.apply(detail)
        } else {
            let row = LibraryPlaylist(id: id)
            row.apply(detail)
            context.insert(row)
        }
        try context.save()
        notePlaylistEdit(id)
    }

    func removePlaylist(id: String) throws {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        for row in try context.fetch(FetchDescriptor<LibraryPlaylist>(predicate: #Predicate { $0.id == id })) {
            context.delete(row)
        }
        try context.save()
        notePlaylistEdit(id)
    }
}

/// Computes the new order of a playlist. Positions count from 0; invalid ones are skipped.
public enum PlaylistOrder {
    /// Moves the entries at `indexes` in front of the entry now at `destination`
    /// (`destination == ids.count`: to the end). They keep their order relative to each other.
    public static func moving(_ indexes: some Sequence<Int>, before destination: Int, in ids: [String]) -> [String] {
        let moving = Set(indexes).filter { ids.indices.contains($0) }.sorted()
        guard !moving.isEmpty else { return ids }
        let destination = min(max(destination, 0), ids.count)
        var result = ids
        for index in moving.reversed() { result.remove(at: index) }
        result.insert(contentsOf: moving.map { ids[$0] }, at: destination - moving.count { $0 < destination })
        return result
    }

    public static func removing(_ indexes: some Sequence<Int>, from ids: [String]) -> [String] {
        let removing = Set(indexes)
        return ids.enumerated().filter { !removing.contains($0.offset) }.map(\.element)
    }

    /// Carries a change (`base` → `desired`) over to the state `fresh` the playlist has in the meantime.
    ///
    /// The desired order wins. Whatever is missing in `fresh` compared with `base` was removed elsewhere
    /// and stays gone; whatever is new there was added elsewhere and goes to the end. The same track
    /// may appear more than once: counting is per occurrence.
    public static func rebasing(_ desired: [String], from base: [String], onto fresh: [String]) -> [String] {
        guard fresh != base else { return desired }
        var inBase: [String: Int] = [:]
        for id in base { inBase[id, default: 0] += 1 }
        var inFresh: [String: Int] = [:]
        for id in fresh { inFresh[id, default: 0] += 1 }

        // Removed elsewhere: take it out of the desired order, starting from the back.
        var removed: [String: Int] = [:]
        for (id, count) in inBase where count > (inFresh[id] ?? 0) {
            removed[id] = count - (inFresh[id] ?? 0)
        }
        var result: [String] = []
        for id in desired.reversed() {
            if let left = removed[id], left > 0 {
                removed[id] = left - 1
            } else {
                result.append(id)
            }
        }
        result.reverse()

        // Added elsewhere: everything beyond the occurrences in `base`, in the server's order.
        var known = inBase
        for id in fresh {
            if let left = known[id], left > 0 {
                known[id] = left - 1
            } else {
                result.append(id)
            }
        }
        return result
    }
}
