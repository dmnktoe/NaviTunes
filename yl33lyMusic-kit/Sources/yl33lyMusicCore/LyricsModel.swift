import Foundation
import NavidromeKit
import Observation
import OSLog

@Observable
public final class LyricsModel {
    public enum State: Equatable {
        case idle
        case loading
        case loaded(Lyrics)
        case notFound
        case unreachable
    }

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Lyrics")
    private static let cacheSize = 8

    public private(set) var state: State = .idle
    public private(set) var trackID: String?

    private let client: SubsonicClient
    private let playback: Playback
    @ObservationIgnored private var cache: [String: Lyrics?] = [:]
    @ObservationIgnored private var cacheOrder: [String] = []

    public init(client: SubsonicClient, playback: Playback) {
        self.client = client
        self.playback = playback
    }

    public var lyrics: Lyrics? {
        guard case .loaded(let lyrics) = state, trackID == playback.track?.id else { return nil }
        return lyrics
    }

    public var currentLineIndex: Int? {
        guard let lyrics, lyrics.isSynced else { return nil }
        return lyrics.currentLineIndex(at: playback.position(at: Date()))
    }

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
            guard trackID == id else { return }
            state = lyrics.map(State.loaded) ?? .notFound
        } catch is CancellationError {
            if trackID == id { state = .idle }
        } catch let error as NavidromeError where error.isConnectivityProblem {
            Self.log.error("Lyrics not loaded: \(String(describing: error), privacy: .public)")
            if trackID == id { state = .unreachable }
        } catch {
            Self.log.error("Lyrics not loaded: \(String(describing: error), privacy: .public)")
            if trackID == id { state = .notFound }
        }
    }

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

