#if os(macOS)
import AppKit
#else
import UIKit
#endif
import LibraryStore
import MediaPlayer
import OSLog

/// Connection to the system: media keys, Control Center and Now Playing.
///
/// The system (macOS and iOS alike) calls the key commands on an arbitrary thread. That's why the callbacks are created
/// in functions not bound to the main thread and only forward the command from there.
public final class NowPlayingCenter {
    public enum Command: Sendable {
        case play, pause, toggle, next, previous
        case seek(TimeInterval)
    }

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Playback")

    private let covers: CoverArtCache
    private var registrations: [Registration] = []
    private var shownTrackID: String?
    private var artwork: MPMediaItemArtwork?

    public init(covers: CoverArtCache, handler: @escaping @MainActor @Sendable (Command) -> Void) {
        self.covers = covers
        registrations = Self.register(handler)
    }

    public func unregister() {
        for registration in registrations {
            registration.command.removeTarget(registration.target)
        }
        registrations = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        Self.report(.stopped)
    }

    private nonisolated struct Registration {
        let command: MPRemoteCommand
        let target: Any
    }

    private nonisolated static func register(_ handler: @escaping @MainActor @Sendable (Command) -> Void) -> [Registration] {
        let center = MPRemoteCommandCenter.shared()
        func add(_ command: MPRemoteCommand, _ make: @escaping @Sendable (MPRemoteCommandEvent) -> Command?) -> Registration {
            command.isEnabled = true
            let target = command.addTarget { event in
                guard let value = make(event) else { return .commandFailed }
                Task { @MainActor in handler(value) }
                return .success
            }
            return Registration(command: command, target: target)
        }
        return [
            add(center.playCommand) { _ in .play },
            add(center.pauseCommand) { _ in .pause },
            add(center.togglePlayPauseCommand) { _ in .toggle },
            add(center.nextTrackCommand) { _ in .next },
            add(center.previousTrackCommand) { _ in .previous },
            add(center.changePlaybackPositionCommand) { event in
                (event as? MPChangePlaybackPositionCommandEvent).map { .seek($0.positionTime) }
            },
        ]
    }

    /// Tells the system what is playing. Call on track change, start, pause and seek; in between the
    /// system advances the position by itself.
    public func update(track: TrackRow?, status: Playback.Status, position: TimeInterval) {
        let center = MPNowPlayingInfoCenter.default()
        guard let track else {
            shownTrackID = nil
            artwork = nil
            center.nowPlayingInfo = nil
            Self.report(.stopped)
            return
        }
        if shownTrackID != track.id {
            shownTrackID = track.id
            artwork = nil
            loadArtwork(for: track)
        }
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: Double(track.duration),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            MPNowPlayingInfoPropertyPlaybackRate: status == .playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        center.nowPlayingInfo = info
        Self.report(status == .paused ? .paused : .playing)
        if AppProfile.logsAudio {
            let state = status == .paused ? "paused" : "playing"
            Self.log.info("Reported to the system: “\(track.title)” \(state, privacy: .public) at \(position, format: .fixed(precision: 1)) s, cover=\(self.artwork != nil)")
        }
    }

    private func loadArtwork(for track: TrackRow) {
        guard let cover = track.coverArt else { return }
        Task {
            guard let image = try? await covers.image(id: cover, size: .large), shownTrackID == track.id else { return }
            let artwork = Self.makeArtwork(image)
            self.artwork = artwork
            var info = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
            info[MPMediaItemPropertyArtwork] = artwork
            MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        }
    }

    /// macOS has no audio session and needs the state explicitly; iOS derives it by itself.
    private static func report(_ state: MPNowPlayingPlaybackState) {
        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = state
        #endif
    }

    /// The system also requests the artwork on an arbitrary thread.
    private nonisolated static func makeArtwork(_ image: CGImage) -> MPMediaItemArtwork {
        let size = CGSize(width: image.width, height: image.height)
        #if os(macOS)
        return MPMediaItemArtwork(boundsSize: size) { _ in NSImage(cgImage: image, size: size) }
        #else
        return MPMediaItemArtwork(boundsSize: size) { _ in UIImage(cgImage: image) }
        #endif
    }
}

extension NowPlayingCenter {
    /// Shows an internet radio station instead of a track: a live stream, without duration or position.
    /// `RadioPlayer` calls this; `Playback` leaves Now Playing alone while the radio is active.
    public static func showStation(name: String, streamTitle: String?, isPlaying: Bool) {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: name,
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        if let streamTitle { info[MPMediaItemPropertyArtist] = streamTitle }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        report(isPlaying ? .playing : .paused)
    }
}
