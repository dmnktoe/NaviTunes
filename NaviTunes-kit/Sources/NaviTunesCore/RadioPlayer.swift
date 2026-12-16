import AudioEngine
import AVFoundation
import Foundation
import NavidromeKit
import Observation
import OSLog

/// Internet radio: the stations configured on the server, and the one playing.
///
/// The app's own player needs files of known length; a radio stream never ends. So the radio plays on
/// its own `AVPlayer`, beside `Playback`. The two take turns: starting a station pauses the library, and
/// starting the library stops the radio (`Playback` calls `stop()` through its `radio` property). While a
/// station is active, the system's Now Playing info shows it and the media keys control it.
@Observable
public final class RadioPlayer {
    public enum Status: Equatable {
        case stopped
        /// Connecting or buffering.
        case loading
        case playing
        case paused
    }

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Radio")
    /// How often the player's state is checked, like `Playback` does with its player.
    private static let pollInterval: Duration = .milliseconds(500)

    public private(set) var stations: [InternetRadioStation] = []
    /// `true` once the list was asked for, successfully or not.
    public private(set) var hasLoadedStations = false
    public private(set) var isLoadingStations = false
    /// Why the list could not be loaded.
    public private(set) var stationsError: String?

    /// The station playing or paused; `nil` when the radio is off.
    public private(set) var station: InternetRadioStation?
    public private(set) var status: Status = .stopped
    /// The title the stream reports (ICY metadata of Shoutcast and Icecast streams), if any.
    public private(set) var streamTitle: String?
    /// Why the last station couldn't be played.
    public private(set) var error: String?

    /// A station is selected; it owns Now Playing and the media keys.
    public var isActive: Bool { station != nil }
    public var isPlaying: Bool { status == .playing || status == .loading }

    private let client: SubsonicClient
    @ObservationIgnored private weak var playback: Playback?
    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var titles: StreamTitleReceiver?
    @ObservationIgnored private var watcher: Task<Void, Never>?
    /// Playing was asked for; when `false` the player is paused on purpose.
    @ObservationIgnored private var wantsToPlay = false

    public init(client: SubsonicClient, playback: Playback) {
        self.client = client
        self.playback = playback
        playback.radio = self
    }

    // MARK: - Stations

    /// Loads the stations from the server. Runs again on every call (pull to refresh).
    public func loadStations() async {
        guard !isLoadingStations else { return }
        // Demo data has no server behind it.
        guard AppProfile.demoTrackCount == nil else {
            hasLoadedStations = true
            return
        }
        isLoadingStations = true
        defer { isLoadingStations = false }
        do {
            let loaded = try await client.internetRadioStations()
            stations = loaded.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            stationsError = nil
        } catch is CancellationError {
            return
        } catch let error as NavidromeError where error.isConnectivityProblem {
            Self.log.error("Stations not loaded: \(String(describing: error), privacy: .public)")
            stationsError = String(localized: "Server Unreachable")
        } catch {
            Self.log.error("Stations not loaded: \(String(describing: error), privacy: .public)")
            stationsError = error.localizedDescription
        }
        hasLoadedStations = true
    }

    // MARK: - Controls

    /// Starts a station. Library playback pauses.
    public func play(_ station: InternetRadioStation) {
        guard let url = station.streamURL else {
            error = String(localized: "This station has no stream address.")
            return
        }
        playback?.pause()
        stopPlayer()
        #if os(iOS)
        do {
            try PlaybackSession.activate()
        } catch {
            Self.log.error("Audio session not active: \(String(describing: error), privacy: .public)")
        }
        #endif

        let item = AVPlayerItem(url: url)
        let stationID = station.id
        let receiver = StreamTitleReceiver { [weak self] title in
            self?.show(streamTitle: title, stationID: stationID)
        }
        let output = AVPlayerItemMetadataOutput(identifiers: nil)
        output.setDelegate(receiver, queue: DispatchQueue.main)
        item.add(output)

        let player = AVPlayer(playerItem: item)
        player.volume = currentVolume
        self.player = player
        titles = receiver
        self.station = station
        streamTitle = nil
        error = nil
        wantsToPlay = true
        status = .loading
        player.play()
        startWatching()
        publish()
        Self.log.info("Radio started")
    }

    public func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            resume()
        }
    }

    public func pause() {
        guard let player, station != nil else { return }
        wantsToPlay = false
        player.pause()
        status = .paused
        publish()
    }

    /// Continues the paused station. A live stream picks up live, not where it was paused.
    public func resume() {
        guard let station, !isPlaying else { return }
        play(station)
    }

    /// Turns the radio off. Now Playing goes back to the library.
    public func stop() {
        guard station != nil || player != nil else { return }
        stopPlayer()
        station = nil
        status = .stopped
        streamTitle = nil
        wantsToPlay = false
        playback?.radioDidStop()
        Self.log.info("Radio stopped")
    }

    /// Media keys and Control Center while a station is active. Skipping and seeking mean nothing for a stream.
    func handle(_ command: NowPlayingCenter.Command) {
        switch command {
        case .play: resume()
        case .pause: pause()
        case .toggle: togglePlayPause()
        case .next, .previous, .seek: break
        }
    }

    // MARK: - Player

    /// The library's volume slider applies to the radio too, with the same curve.
    private var currentVolume: Float {
        guard let playback else { return 1 }
        return Float(playback.volume * playback.volume)
    }

    private func stopPlayer() {
        watcher?.cancel()
        watcher = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        titles = nil
    }

    private func startWatching() {
        watcher?.cancel()
        watcher = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.pollInterval)
                guard let self, !Task.isCancelled else { return }
                self.poll()
            }
        }
    }

    private func poll() {
        guard let player, station != nil else { return }
        if let item = player.currentItem, item.status == .failed {
            fail(item.error)
            return
        }
        let volume = currentVolume
        if player.volume != volume { player.volume = volume }
        guard wantsToPlay else { return }
        let current: Status
        switch player.timeControlStatus {
        case .playing: current = .playing
        case .waitingToPlayAtSpecifiedRate: current = .loading
        // Paused by the system (interruption, the stream ended).
        case .paused: current = .paused
        @unknown default: current = status
        }
        if current != status {
            status = current
            publish()
        }
    }

    private func fail(_ underlying: (any Error)?) {
        // AVPlayer errors carry the stream address, which names the server.
        Self.log.error("Station not playable: \(String(describing: underlying), privacy: .private)")
        stop()
        error = String(localized: "The station can’t be played.")
    }

    private func show(streamTitle title: String, stationID: String) {
        guard station?.id == stationID, title != streamTitle else { return }
        streamTitle = title
        publish()
    }

    private func publish() {
        guard let station else { return }
        NowPlayingCenter.showStation(name: station.name, streamTitle: streamTitle, isPlaying: isPlaying)
    }
}

/// Receives the stream's timed metadata on the main queue and passes on the title.
///
/// Shoutcast and Icecast streams send the current song as `StreamTitle` (ICY metadata); other streams
/// may carry a common title.
private nonisolated final class StreamTitleReceiver: NSObject, AVPlayerItemMetadataOutputPushDelegate, @unchecked Sendable {
    private let onTitle: @MainActor @Sendable (String) -> Void

    init(onTitle: @escaping @MainActor @Sendable (String) -> Void) {
        self.onTitle = onTitle
        super.init()
    }

    func metadataOutput(
        _ output: AVPlayerItemMetadataOutput,
        didOutputTimedMetadataGroups groups: [AVTimedMetadataGroup],
        from track: AVPlayerItemTrack?
    ) {
        guard let title = Self.title(in: groups) else { return }
        let onTitle = onTitle
        Task { @MainActor in onTitle(title) }
    }

    private static func title(in groups: [AVTimedMetadataGroup]) -> String? {
        for group in groups {
            for item in group.items where item.identifier == .icyMetadataStreamTitle || item.commonKey == .commonKeyTitle {
                if let text = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                    return text
                }
            }
        }
        return nil
    }
}
