#if os(macOS)
import AppKit
#else
import UIKit
#endif
import LibraryStore
import MediaPlayer
import OSLog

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
        Self.commandMode = nil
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

    public func update(track: TrackRow?, status: Playback.Status, position: TimeInterval) {
        let center = MPNowPlayingInfoCenter.default()
        guard let track else {
            shownTrackID = nil
            artwork = nil
            center.nowPlayingInfo = nil
            Self.report(.stopped)
            return
        }
        Self.configureCommands(.music)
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

    private static func report(_ state: MPNowPlayingPlaybackState) {
        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = state
        #endif
    }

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
    public static func showStation(name: String, streamTitle: String?, isPlaying: Bool, artwork: CGImage?, canSwitchStations: Bool) {
        configureCommands(.radio(canSwitchStations: canSwitchStations))
        var info: [String: Any] = [
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        switch streamTitle.map(StreamSong.init) {
        case .some(let song?):
            info[MPMediaItemPropertyTitle] = song.title
            info[MPMediaItemPropertyArtist] = song.artist
            info[MPMediaItemPropertyAlbumTitle] = name
        case .some(nil):
            info[MPMediaItemPropertyTitle] = streamTitle
            info[MPMediaItemPropertyArtist] = name
            info[MPMediaItemPropertyAlbumTitle] = name
        case nil:
            info[MPMediaItemPropertyTitle] = name
        }
        if let image = artwork ?? StationIcons.brandTile {
            info[MPMediaItemPropertyArtwork] = makeArtwork(image)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        report(isPlaying ? .playing : .paused)
    }

    enum CommandMode: Equatable {
        case music
        case radio(canSwitchStations: Bool)
    }

    private static var commandMode: CommandMode?

    static func configureCommands(_ mode: CommandMode) {
        guard mode != commandMode else { return }
        commandMode = mode
        let center = MPRemoteCommandCenter.shared()
        let canSkip: Bool
        let canSeek: Bool
        switch mode {
        case .music:
            canSkip = true
            canSeek = true
        case .radio(let canSwitchStations):
            canSkip = canSwitchStations
            canSeek = false
        }
        center.playCommand.isEnabled = true
        center.pauseCommand.isEnabled = true
        center.togglePlayPauseCommand.isEnabled = true
        center.nextTrackCommand.isEnabled = canSkip
        center.previousTrackCommand.isEnabled = canSkip
        center.changePlaybackPositionCommand.isEnabled = canSeek
        for command in [
            center.stopCommand, center.skipForwardCommand, center.skipBackwardCommand,
            center.seekForwardCommand, center.seekBackwardCommand, center.changePlaybackRateCommand,
        ] {
            command.isEnabled = false
        }
    }
}

nonisolated struct StreamSong: Equatable, Sendable {
    let artist: String
    let title: String

    init?(_ streamTitle: String) {
        guard let separator = Self.separators.first(where: streamTitle.contains) else { return nil }
        let parts = streamTitle.components(separatedBy: separator)
        guard parts.count == 2 else { return nil }
        let artist = parts[0].trimmingCharacters(in: .whitespaces)
        let title = parts[1].trimmingCharacters(in: .whitespaces)
        guard !artist.isEmpty, !title.isEmpty else { return nil }
        self.init(artist: artist, title: title)
    }

    init(artist: String, title: String) {
        self.artist = artist
        self.title = title
    }

    private static let separators = [" - ", " – ", " — "]
}

