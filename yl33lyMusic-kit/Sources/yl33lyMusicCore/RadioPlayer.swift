import AudioEngine
import AVFoundation
import CoreGraphics
import Foundation
import NavidromeKit
import Observation
import OSLog

@Observable
public final class RadioPlayer {
    public enum Status: Equatable {
        case stopped
        case loading
        case playing
        case paused
    }

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Radio")
    private static let pollInterval: Duration = .milliseconds(500)

    public private(set) var stations: [InternetRadioStation] = []
    public private(set) var hasLoadedStations = false
    public private(set) var isLoadingStations = false
    public private(set) var stationsError: String?

    public private(set) var station: InternetRadioStation?
    public private(set) var status: Status = .stopped
    public private(set) var streamTitle: String?
    public private(set) var stationImage: CGImage?

    public var isActive: Bool { station != nil }
    public var isPlaying: Bool { status == .playing || status == .loading }
    public var canSwitchStations: Bool { stations.filter { $0.streamURL != nil }.count > 1 }

    private let client: SubsonicClient
    @ObservationIgnored private weak var playback: Playback?
    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var titles: StreamTitleReceiver?
    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored private var imageTask: Task<Void, Never>?
    @ObservationIgnored private var wantsToPlay = false

    @ObservationIgnored private let notices: NoticeCenter

    public init(client: SubsonicClient, playback: Playback, notices: NoticeCenter = NoticeCenter()) {
        self.client = client
        self.notices = notices
        self.playback = playback
        playback.radio = self
    }

    // MARK: - Stations

    public func loadStations() async {
        guard !isLoadingStations else { return }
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

    public func play(_ station: InternetRadioStation) {
        guard let url = station.streamURL else {
            notices.post(.stationWithoutStream(name: station.name))
            return
        }
        playback?.pause()
        stopPlayer()
        #if os(iOS)
        Task {
            do {
                try await PlaybackSession.activate()
            } catch {
                Self.log.error("Audio session not active: \(String(describing: error), privacy: .public)")
            }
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
        if self.station?.id != station.id { loadImage(for: station) }
        self.station = station
        streamTitle = nil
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

    public func resume() {
        guard let station, !isPlaying else { return }
        play(station)
    }

    public func stop() {
        guard station != nil || player != nil else { return }
        stopPlayer()
        station = nil
        status = .stopped
        streamTitle = nil
        imageTask?.cancel()
        stationImage = nil
        wantsToPlay = false
        playback?.radioDidStop()
        Self.log.info("Radio stopped")
    }

    public func playAdjacentStation(by offset: Int) {
        let playable = stations.filter { $0.streamURL != nil }
        guard !playable.isEmpty else { return }
        let index = station.flatMap { current in playable.firstIndex { $0.id == current.id } }
        let next: Int
        if let index {
            next = (index + offset % playable.count + playable.count) % playable.count
        } else {
            next = offset < 0 ? playable.count - 1 : 0
        }
        play(playable[next])
    }

    func handle(_ command: NowPlayingCenter.Command) {
        switch command {
        case .play: resume()
        case .pause: pause()
        case .toggle: togglePlayPause()
        case .next: playAdjacentStation(by: 1)
        case .previous: playAdjacentStation(by: -1)
        case .seek: break
        }
    }

    // MARK: - Player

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
        case .paused: current = .paused
        @unknown default: current = status
        }
        if current != status {
            status = current
            publish()
        }
    }

    private func fail(_ underlying: (any Error)?) {
        Self.log.error("Station not playable: \(String(describing: underlying), privacy: .private)")
        let failed = station
        stop()
        if let failed { notices.post(.stationUnplayable(name: failed.name, stationID: failed.id)) }
    }

    private func show(streamTitle title: String, stationID: String) {
        guard station?.id == stationID, title != streamTitle else { return }
        streamTitle = title
        publish()
    }

    private func loadImage(for station: InternetRadioStation) {
        imageTask?.cancel()
        stationImage = StationIcons.shared.cachedImage(for: station).flatMap(StationIcons.tile)
        guard stationImage == nil else { return }
        let stationID = station.id
        imageTask = Task { [weak self] in
            let image = await StationIcons.shared.image(for: station)
            guard let self, !Task.isCancelled, self.station?.id == stationID, let image else { return }
            self.stationImage = StationIcons.tile(image)
            self.publish()
        }
    }

    private func publish() {
        guard let station else { return }
        NowPlayingCenter.showStation(
            name: station.name, streamTitle: streamTitle, isPlaying: isPlaying, artwork: stationImage,
            canSwitchStations: canSwitchStations
        )
    }
}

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

