import Foundation
import NavidromeKit
import SwiftData

// Änderungen gehen zuerst an den Server. Erst wenn er sie angenommen hat, landen sie im lokalen
// Spiegel: So zeigt der Spiegel nie etwas, das der Server nicht kennt.

extension Library {
    /// Bewertet Titel mit 0 bis 5 Sternen (0 entfernt die Bewertung).
    /// - Parameter client: `nil` ändert nur den lokalen Spiegel (für Tests und Vorführdaten).
    public func setRating(_ rating: Int, trackIDs: [String], using client: SubsonicClient?) async throws {
        let rating = min(max(rating, 0), 5)
        guard !trackIDs.isEmpty else { return }
        if let client {
            var done: [String] = []
            do {
                for id in trackIDs {
                    try await client.setRating(id: id, rating: rating)
                    done.append(id)
                }
            } catch {
                // Was der Server schon angenommen hat, gilt auch lokal.
                try? await synchronizer.writeRating(rating, trackIDs: done)
                throw error
            }
        }
        try await synchronizer.writeRating(rating, trackIDs: trackIDs)
    }

    /// Markiert Titel als Favoriten oder entfernt die Markierung.
    public func setStarred(_ starred: Bool, trackIDs: [String], using client: SubsonicClient?) async throws {
        guard !trackIDs.isEmpty else { return }
        if let client {
            if starred {
                try await client.star(songIDs: trackIDs)
            } else {
                try await client.unstar(songIDs: trackIDs)
            }
        }
        try await synchronizer.writeStarred(starred ? Date() : nil, trackIDs: trackIDs)
    }
}

extension Library {
    /// Zählt eine Wiedergabe im lokalen Spiegel, so wie der Server sie nach dem Melden zählt.
    /// Das Melden selbst (`SubsonicClient.scrobble`) geschieht davor und getrennt.
    public func recordPlay(trackID: String, at date: Date) async throws {
        try await synchronizer.writePlay(trackID: trackID, at: date)
    }
}

/// Was die App an einem Titel zuletzt selbst geändert hat, mit dem Zählerstand der Änderung.
struct TrackEdit {
    var rating: Int?
    var ratingAt = 0
    var isStarred: Bool?
    var starredAt = 0
}

extension LibrarySynchronizer {
    func writePlay(trackID: String, at date: Date) throws {
        try update([trackID]) { track in
            track.playCount += 1
            if track.lastPlayed.map({ $0 < date }) ?? true { track.lastPlayed = date }
        }
    }

    func writeRating(_ rating: Int, trackIDs: [String]) throws {
        try update(trackIDs) { $0.rating = rating }
        trackEditCount += 1
        for id in trackIDs {
            trackEdits[id, default: TrackEdit()].rating = rating
            trackEdits[id, default: TrackEdit()].ratingAt = trackEditCount
        }
    }

    func writeStarred(_ date: Date?, trackIDs: [String]) throws {
        try update(trackIDs) { track in
            // Ein vorhandenes Datum bleibt, damit „Favorit seit“ stimmt.
            if date == nil || track.starred == nil { track.starred = date }
        }
        trackEditCount += 1
        for id in trackIDs {
            trackEdits[id, default: TrackEdit()].isStarred = date != nil
            trackEdits[id, default: TrackEdit()].starredAt = trackEditCount
        }
    }

    /// Schreibt Bewertungen und Favoriten noch einmal, die nach dem Zählerstand `start` geändert wurden,
    /// und vergisst alle älteren: Die kennt der Server schon.
    func reapplyTrackEdits(since start: Int) throws {
        trackEdits = trackEdits.filter { max($0.value.ratingAt, $0.value.starredAt) > start }
        let recent = trackEdits
        guard !recent.isEmpty else { return }
        try update(Array(recent.keys)) { track in
            guard let edit = recent[track.id] else { return }
            if edit.ratingAt > start, let rating = edit.rating, track.rating != rating { track.rating = rating }
            if edit.starredAt > start, let isStarred = edit.isStarred {
                if !isStarred {
                    if track.starred != nil { track.starred = nil }
                } else if track.starred == nil {
                    track.starred = Date()
                }
            }
        }
    }

    private func update(_ ids: [String], _ change: (LibraryTrack) -> Void) throws {
        for chunk in ids.chunked(into: 500) {
            let context = ModelContext(container)
            context.autosaveEnabled = false
            for track in try context.fetch(FetchDescriptor<LibraryTrack>(predicate: #Predicate { chunk.contains($0.id) })) {
                change(track)
            }
            try context.save()
        }
    }
}
