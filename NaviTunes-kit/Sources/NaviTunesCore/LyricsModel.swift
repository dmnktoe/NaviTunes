import Foundation
import NavidromeKit
import Observation
import OSLog

/// The lyrics of the current track, for the lyrics sheet (iOS) and window (Mac).
///
/// Loads only when a view asks (`load()`), never for every track that plays. The last few results stay
/// in memory, so going back and forth between tracks doesn't ask the server again.
@Observable
public final class LyricsModel {
    public enum State: Equatable {
        /// Nothing is playing, or nothing was asked yet.
        case idle
        case loading
        case loaded(Lyrics)
        /// The server has no lyrics for the track (or doesn't support lyrics).
        case notFound
        /// The server could not be reached.
        case unreachable
    }

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Lyrics")
    /// Results kept in memory.
    private static let cacheSize = 8

    public private(set) var state: State = .idle
    /// The track the state belongs to.
    public private(set) var trackID: String?

    private let client: SubsonicClient
    private let playback: Playback
    /// `nil` means the server has no lyrics for the track.
    @ObservationIgnored private var cache: [String: Lyrics?] = [:]
    @ObservationIgnored private var cacheOrder: [String] = []

    public init(client: SubsonicClient, playback: Playback) {
        self.client = client
        self.playback = playback
    }

    /// The loaded lyrics, if they belong to the current track.
    public var lyrics: Lyrics? {
        guard case .loaded(let lyrics) = state, trackID == playback.track?.id else { return nil }
        return lyrics
    }

    /// Index of the line being sung right now, for synced lyrics of the current track.
    /// Reading it makes a view follow the playback position.
    public var currentLineIndex: Int? {
        guard let lyrics, lyrics.isSynced else { return nil }
        return lyrics.currentLineIndex(at: playback.position(at: Date()))
    }

    /// Loads the lyrics of the current track, from memory if they were loaded before.
    /// Views call this when they appear and whenever the track changes.
    public func load() async {
        guard let track = playback.track else {
            trackID = nil
            state = .idle
            return
        }
        let id = track.id
        if trackID == id, state != .unreachable, state != .idle { return }
        trackID = id
        if let cached = cache[id] {
            state = cached.map(State.loaded) ?? .notFound
            return
        }
        // Demo tracks don't exist on any server.
        guard AppProfile.demoTrackCount == nil else {
            state = .notFound
            return
        }
        state = .loading
        do {
            let all = try await client.lyrics(songID: id)
            var lyrics = Lyrics.best(of: all).map { Lyrics($0) }
            if lyrics?.isEmpty == true { lyrics = nil }
            remember(lyrics, for: id)
            // The track may have changed while loading; then a newer call owns the state.
            guard trackID == id else { return }
            state = lyrics.map(State.loaded) ?? .notFound
        } catch is CancellationError {
            if trackID == id { state = .idle }
        } catch let error as NavidromeError where error.isConnectivityProblem {
            Self.log.error("Lyrics not loaded: \(String(describing: error), privacy: .public)")
            if trackID == id { state = .unreachable }
        } catch {
            // An older server without the lyrics extension answers with an error: as good as no lyrics.
            Self.log.error("Lyrics not loaded: \(String(describing: error), privacy: .public)")
            if trackID == id { state = .notFound }
        }
    }

    /// Loads again after the server could not be reached.
    public func retry() async {
        if let trackID { forget(trackID) }
        state = .idle
        await load()
    }

    private func remember(_ lyrics: Lyrics?, for id: String) {
        forget(id)
        cache[id] = .some(lyrics)
        cacheOrder.append(id)
        while cacheOrder.count > Self.cacheSize {
            cache[cacheOrder.removeFirst()] = nil
        }
    }

    private func forget(_ id: String) {
        cache[id] = nil
        cacheOrder.removeAll { $0 == id }
    }
}
