import Foundation
import NavidromeKit
import SwiftData

// Changes go to the server first. Only once it has accepted them do they land in the local
// mirror, so the mirror never shows anything the server does not know.

extension Library {
    /// Rates tracks with 0 to 5 stars (0 removes the rating).
    /// - Parameter client: `nil` changes only the local mirror (for tests and demo data).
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
                // Whatever the server has already accepted applies locally too.
                try? await synchronizer.writeRating(rating, trackIDs: done)
                throw error
            }
        }
        try await synchronizer.writeRating(rating, trackIDs: trackIDs)
    }

    /// Marks tracks as favorites or removes the mark.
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
    /// Counts a play in the local mirror, the way the server counts it after it was reported.
    /// The report itself (`SubsonicClient.scrobble`) happens before and separately.
    public func recordPlay(trackID: String, at date: Date) async throws {
        try await synchronizer.writePlay(trackID: trackID, at: date)
    }
}

/// What the app itself last changed on a track, with the counter value of the change.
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
            // An existing date stays, so that "favorite since" is correct.
            if date == nil || track.starred == nil { track.starred = date }
        }
        trackEditCount += 1
        for id in trackIDs {
            trackEdits[id, default: TrackEdit()].isStarred = date != nil
            trackEdits[id, default: TrackEdit()].starredAt = trackEditCount
        }
    }

    /// Writes again the ratings and favorites changed after counter value `start`,
    /// and forgets all older ones: the server already knows them.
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
