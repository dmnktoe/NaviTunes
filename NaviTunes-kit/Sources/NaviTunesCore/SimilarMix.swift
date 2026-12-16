import Foundation
import LibraryStore
import NavidromeKit
import OSLog

extension AppModel.Session {
    private static let mixLog = Logger(subsystem: AppProfile.bundleID, category: "Playback")

    public func playSimilar(to track: TrackRow) async {
        var suggestions: [String] = []
        if AppProfile.demoTrackCount == nil {
            do {
                suggestions = try await client.similarSongs(id: track.id, count: TrackMix.limit).map(\.id)
            } catch is CancellationError {
                return
            } catch {
                Self.mixLog.error("Similar songs not loaded: \(String(describing: error), privacy: .public)")
            }
        }
        let known = Set(content.rows(for: suggestions).map(\.id))
        var ids = TrackMix.fromSuggestions(seedID: track.id, suggestionIDs: suggestions, knownIDs: known)
        let fromServer = !ids.isEmpty
        if !fromServer {
            ids = await Self.localMix(seed: track, tracks: content.tracks)
        }
        Self.mixLog.info("Similar songs: \(ids.count) tracks, from the server=\(fromServer)")
        guard !ids.isEmpty else {
            playback.showNotice(String(localized: "No similar songs found."))
            return
        }
        playback.play(trackIDs: ids, startAt: 0)
    }

    @concurrent
    private nonisolated static func localMix(seed: TrackRow, tracks: [TrackRow]) async -> [String] {
        TrackMix.local(seed: seed, in: tracks)
    }
}

