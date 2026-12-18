import Foundation
import NavidromeKit
import SwiftData

extension Library {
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

    @discardableResult
    public func addToPlaylist(id: String, trackIDs: [String], using client: SubsonicClient) async throws -> [String]? {
        guard !trackIDs.isEmpty else { return nil }
        try await client.updatePlaylist(id: id, addingSongIDs: trackIDs)
        return try await refreshPlaylist(id: id, using: client)
    }

    public func removeFromPlaylist(id: String, indexes: [Int], using client: SubsonicClient) async throws {
        guard !indexes.isEmpty else { return }
        try await client.updatePlaylist(id: id, removingIndexes: indexes.sorted())
        try await refreshPlaylist(id: id, using: client)
    }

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

public enum PlaylistOrder {
    public static func moving(_ indexes: some Sequence<Int>, before destination: Int, in ids: [String]) -> [String] {
        applyingMove(indexes, before: destination, in: ids)
    }

    public static func applyingMove<Element>(_ indexes: some Sequence<Int>, before destination: Int, in ids: [Element]) -> [Element] {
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

    public static func rebasing(_ desired: [String], from base: [String], onto fresh: [String]) -> [String] {
        guard fresh != base else { return desired }
        var inBase: [String: Int] = [:]
        for id in base { inBase[id, default: 0] += 1 }
        var inFresh: [String: Int] = [:]
        for id in fresh { inFresh[id, default: 0] += 1 }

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

