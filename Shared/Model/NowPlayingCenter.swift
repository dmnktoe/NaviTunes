#if os(macOS)
import AppKit
#else
import UIKit
#endif
import LibraryStore
import MediaPlayer
import OSLog

/// Verbindung zum System: Medientasten, Kontrollzentrum und „Jetzt läuft“.
///
/// Das System (macOS wie iOS) ruft die Tastenbefehle auf einem beliebigen Thread auf. Deshalb entstehen die Rückrufe in
/// Funktionen ohne Bindung an den Hauptthread und reichen den Befehl erst von dort weiter.
final class NowPlayingCenter {
    enum Command: Sendable {
        case play, pause, toggle, next, previous
        case seek(TimeInterval)
    }

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Wiedergabe")

    private let covers: CoverArtCache
    private var registrations: [Registration] = []
    private var shownTrackID: String?
    private var artwork: MPMediaItemArtwork?

    init(covers: CoverArtCache, handler: @escaping @MainActor @Sendable (Command) -> Void) {
        self.covers = covers
        registrations = Self.register(handler)
    }

    func unregister() {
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

    /// Meldet dem System, was läuft. Aufzurufen bei Titelwechsel, Start, Pause und Spulen; dazwischen
    /// rechnet das System die Stelle selbst weiter.
    func update(track: TrackRow?, status: Playback.Status, position: TimeInterval) {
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
            let state = status == .paused ? "angehalten" : "läuft"
            Self.log.info("Ans System gemeldet: „\(track.title, privacy: .public)“ \(state, privacy: .public) bei \(position, format: .fixed(precision: 1)) s, Cover=\(self.artwork != nil)")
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

    /// macOS kennt keine Audiositzung und braucht den Zustand ausdrücklich; iOS leitet ihn selbst ab.
    private static func report(_ state: MPNowPlayingPlaybackState) {
        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = state
        #endif
    }

    /// Auch das Cover fragt das System auf einem beliebigen Thread ab.
    private nonisolated static func makeArtwork(_ image: CGImage) -> MPMediaItemArtwork {
        let size = CGSize(width: image.width, height: image.height)
        #if os(macOS)
        return MPMediaItemArtwork(boundsSize: size) { _ in NSImage(cgImage: image, size: size) }
        #else
        return MPMediaItemArtwork(boundsSize: size) { _ in UIImage(cgImage: image) }
        #endif
    }
}
