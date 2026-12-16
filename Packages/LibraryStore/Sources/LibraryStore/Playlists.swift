import Foundation
import NavidromeKit
import SwiftData

// Wiedergabelisten bearbeiten. Wie bei Bewertungen geht jede Änderung zuerst an den Server; danach
// holt der Spiegel den Stand der Liste von dort. So stimmen auch Dauer, Titelzahl und Änderungsdatum.

extension Library {
    /// Legt eine Wiedergabeliste an und liefert ihre ID.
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

    /// Hängt Titel ans Ende der Liste. Derselbe Titel darf mehrfach vorkommen.
    /// - Returns: der Inhalt der Liste danach; `nil`, wenn nichts hinzuzufügen war.
    @discardableResult
    public func addToPlaylist(id: String, trackIDs: [String], using client: SubsonicClient) async throws -> [String]? {
        guard !trackIDs.isEmpty else { return nil }
        try await client.updatePlaylist(id: id, addingSongIDs: trackIDs)
        return try await refreshPlaylist(id: id, using: client)
    }

    /// Entfernt die Titel an diesen Stellen der Liste (gezählt ab 0).
    public func removeFromPlaylist(id: String, indexes: [Int], using client: SubsonicClient) async throws {
        guard !indexes.isEmpty else { return }
        try await client.updatePlaylist(id: id, removingIndexes: indexes.sorted())
        try await refreshPlaylist(id: id, using: client)
    }

    /// Ersetzt den Inhalt der Liste, etwa nach dem Umsortieren.
    ///
    /// Mit `base` wird die Änderung auf den Stand übertragen, den der Server gerade hat: Was dort
    /// inzwischen von einem anderen Gerät dazukam oder wegfiel, bleibt so (`PlaylistOrder.rebasing`).
    /// - Parameter base: der Inhalt, von dem die Änderung ausging; `nil` ersetzt ohne nachzusehen.
    /// - Returns: der Inhalt der Liste danach.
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

    /// Holt den Stand einer Liste vom Server in den Spiegel.
    /// - Returns: der Inhalt der Liste.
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

/// Rechnet die neue Reihenfolge einer Wiedergabeliste aus. Stellen zählen ab 0; ungültige werden übergangen.
public enum PlaylistOrder {
    /// Zieht die Einträge an `indexes` vor den Eintrag, der jetzt an `destination` steht
    /// (`destination == ids.count`: ans Ende). Untereinander behalten sie ihre Reihenfolge.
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

    /// Überträgt eine Änderung (`base` → `desired`) auf den Stand `fresh`, den die Liste inzwischen hat.
    ///
    /// Die gewünschte Reihenfolge gilt. Was in `fresh` gegenüber `base` fehlt, wurde anderswo entfernt
    /// und bleibt weg; was dort neu ist, wurde anderswo hinzugefügt und kommt ans Ende. Derselbe Titel
    /// darf mehrfach vorkommen: Gezählt wird je Vorkommen.
    public static func rebasing(_ desired: [String], from base: [String], onto fresh: [String]) -> [String] {
        guard fresh != base else { return desired }
        var inBase: [String: Int] = [:]
        for id in base { inBase[id, default: 0] += 1 }
        var inFresh: [String: Int] = [:]
        for id in fresh { inFresh[id, default: 0] += 1 }

        // Anderswo entfernt: von hinten aus dem Gewünschten nehmen.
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

        // Anderswo hinzugekommen: alles über die Vorkommen in `base` hinaus, in der Reihenfolge des Servers.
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
