import AudioEngine
import Foundation
import LibraryStore
import NavidromeKit
#if os(iOS)
import Network
#endif
import Observation
import OSLog

@Observable
public final class Playback {
    public enum Status: Equatable {
        case stopped
        case loading
        case playing
        case paused
    }

    public typealias Queue = AudioEngine.PlayQueue

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Playback")

    public private(set) var status: Status = .stopped
    public private(set) var track: TrackRow?
    public private(set) var position: TimeInterval = 0
    public private(set) var positionAnchor = PositionAnchor.zero
    public private(set) var downloaded: Double?
    public private(set) var queue = Queue()
    public private(set) var volume: Double
    public private(set) var equalizer: Equalizer

    @ObservationIgnored public var startList: (() -> (trackIDs: [String], start: Int?))?
    @ObservationIgnored public weak var radio: RadioPlayer?
    @ObservationIgnored public var localFile: (@Sendable (String) -> URL?)?

    public var isPlaying: Bool { status == .playing || status == .loading }

    public func isPlaying(from trackIDs: [String]) -> Bool {
        track != nil && queue.sourceOrder.map(\.trackID) == trackIDs
    }

    public var sourceCount: Int { track == nil ? 0 : queue.sourceOrder.count }

    public func isPlaying(fromAnyOrderOf trackIDs: [String]) -> Bool {
        guard track != nil, !trackIDs.isEmpty, queue.sourceOrder.count <= trackIDs.count else { return false }
        return Set(queue.sourceOrder.map(\.trackID)) == Set(trackIDs)
    }
    public var duration: TimeInterval { Double(track?.duration ?? 0) }
    public var isShuffled: Bool { queue.isShuffled }
    public var repeatMode: Queue.RepeatMode { queue.repeatMode }
    public var isPositionRunning: Bool { positionAnchor.rate != 0 }

    public func position(at date: Date) -> TimeInterval {
        positionAnchor.position(at: date, duration: duration)
    }

    private let client: SubsonicClient
    private let library: Library
    private let content: LibraryContent
    private let defaults: UserDefaults
    private let player = AudioPlayer()
    private let commands: AsyncStream<@Sendable (AudioPlayer) async -> Void>.Continuation
    @ObservationIgnored private var nowPlaying: NowPlayingCenter?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []

    private static let reconcileInterval: Duration = AppProfile.logsAudio ? .milliseconds(250) : .seconds(2)
    private static let driftTolerance: TimeInterval = 0.25

    @ObservationIgnored private var token = 0
    @ObservationIgnored private var lastToken = 0

    private struct Preloaded {
        var token: Int
        var entry: Queue.Entry
        var row: TrackRow
        var isTranscoded: Bool
        var transition: AudioPlayer.Transition
    }

    private static let preloadLead: TimeInterval = 30
    @ObservationIgnored private var preloaded: Preloaded?
    @ObservationIgnored private var announced: [Int: Preloaded] = [:]
    @ObservationIgnored private var unpreloadable: Queue.Entry?
    @ObservationIgnored private var quietestPeak: Float = 1
    @ObservationIgnored private var lastPeakAt = ContinuousClock.now
    @ObservationIgnored private var epoch = 0
    @ObservationIgnored private var isTranscoded = false
    @ObservationIgnored private var consecutiveFailures = 0
    @ObservationIgnored private var needsReload = false
    private let scrobbles: ScrobbleBacklog

    @ObservationIgnored private var startedAt = Date()
    @ObservationIgnored private var listened: Duration = .zero
    @ObservationIgnored private var lastTick: ContinuousClock.Instant?
    @ObservationIgnored private var didSubmit = false
    @ObservationIgnored private var lastLog = ContinuousClock.now

    private enum RestoreState {
        case pending
        case running
        case done
        case closed
    }

    @ObservationIgnored private var restoreState = RestoreState.pending
    private let queueFile: QueueSnapshotFile
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var writeTask: Task<Void, Never>?
    @ObservationIgnored private var serverSaveTask: Task<Void, Never>?
    @ObservationIgnored private var lifecycleObserver: (any NSObjectProtocol)?
    private static let saveDelay: Duration = .seconds(5)
    private static let serverSaveDelay: Duration = .seconds(2)
    private static let serverQueueLimit = 1000

    #if os(iOS)
    @ObservationIgnored private var isOnExpensiveNetwork = false
    #endif

    @ObservationIgnored public let notices: NoticeCenter

    public init(
        client: SubsonicClient, library: Library, content: LibraryContent, covers: CoverArtCache,
        defaults: UserDefaults = AppProfile.defaults, notices: NoticeCenter = NoticeCenter()
    ) {
        self.client = client
        self.notices = notices
        self.library = library
        self.content = content
        self.defaults = defaults
        scrobbles = ScrobbleBacklog(location: library.location)
        queueFile = QueueSnapshotFile(location: library.location)
        let (stream, continuation) = AsyncStream<@Sendable (AudioPlayer) async -> Void>.makeStream()
        commands = continuation
        defaults.register(defaults: [
            SettingsKey.volume: SettingsKey.defaultVolume, SettingsKey.crossfadeSeconds: SettingsKey.defaultCrossfadeSeconds,
        ])
        volume = min(max(defaults.double(forKey: SettingsKey.volume), 0), 1)
        equalizer = defaults.data(forKey: SettingsKey.equalizer)
            .flatMap { try? JSONDecoder().decode(Equalizer.self, from: $0) } ?? Equalizer()
        queue.repeatMode = defaults.string(forKey: SettingsKey.repeatMode).flatMap(Queue.RepeatMode.init) ?? .off
        queue.setShuffled(defaults.bool(forKey: SettingsKey.shuffle))

        let player = player
        tasks.append(Task(priority: .medium) {
            for await command in stream { await command(player) }
        })
        tasks.append(Task { [weak self] in
            for await event in player.events { self?.handle(event) }
        })
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.reconcileInterval)
                guard let self else { return }
                self.poll()
            }
        })
        #if os(iOS)
        tasks.append(Task { [weak self] in
            for await path in NWPathMonitor() {
                self?.isOnExpensiveNetwork = path.isExpensive
            }
        })
        #endif

        let gain = Self.gain(volume)
        let metering = AppProfile.logsAudio
        let equalizer = equalizer
        continuation.yield { player in
            await player.setVolume(gain)
            await player.setEqualizer(equalizer)
            if metering { await player.setMetering(true) }
        }
        nowPlaying = NowPlayingCenter(covers: covers) { [weak self] command in
            self?.handle(command)
        }
        lifecycleObserver = NotificationCenter.default.addObserver(
            forName: AppLifecycle.suspendNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.saveQueueNow() }
        }
    }

    public func shutdown() {
        saveQueueNow()
        restoreState = .closed
        if let lifecycleObserver { NotificationCenter.default.removeObserver(lifecycleObserver) }
        lifecycleObserver = nil
        radio?.stop()
        stop()
        nowPlaying?.unregister()
        nowPlaying = nil
        commands.finish()
        for task in tasks.dropFirst() { task.cancel() }
        tasks = []
    }

    // MARK: - Controls

    public func play(trackIDs: [String], startAt index: Int? = nil) {
        guard !trackIDs.isEmpty else { return }
        queue.replace(with: trackIDs, startAt: index)
        consecutiveFailures = 0
        start(queue.current, playing: true)
    }

    public func albumTrackIDs(_ albumID: String) -> [String] {
        content.tracks
            .filter { $0.albumID == albumID }
            .sorted { ($0.discNumber, $0.trackNumber, $0.sortTitle) < ($1.discNumber, $1.trackNumber, $1.sortTitle) }
            .map(\.id)
    }

    public func togglePlayPause() {
        switch status {
        case .playing, .loading:
            pause()
        case .paused:
            resume()
        case .stopped:
            startFromVisibleList()
        }
    }

    public func pause() {
        guard track != nil, isPlaying else { return }
        let now = Date()
        let current = position(at: now)
        status = .paused
        send { await $0.pause() }
        reanchor(at: current, date: now)
        saveQueueNow(toServer: true)
    }

    public func resume() {
        guard let track, status == .paused else {
            if status == .stopped { startFromVisibleList() }
            return
        }
        radio?.stop()
        let current = position(at: Date())
        status = .loading
        lastTick = nil
        if listened == .zero { startedAt = Date() }
        if needsReload {
            needsReload = false
            consecutiveFailures = 0
            token = newToken()
            load(track, at: current, playing: true)
            announce(track)
        } else {
            send { await $0.resume() }
        }
        reanchor(at: current)
    }

    public func next() {
        guard track != nil else { return }
        start(queue.advance(manually: true), playing: status != .paused)
    }

    public func previous() {
        guard track != nil else { return }
        if position(at: Date()) > 3 {
            seek(to: 0)
        } else {
            start(queue.goBack(), playing: status != .paused)
        }
    }

    public func skipBack() {
        guard track != nil, previousEntry != nil else { return }
        start(queue.goBack(), playing: status != .paused)
    }

    public var previousEntry: Queue.Entry? {
        guard let index = queue.currentIndex else { return nil }
        if index > 0 { return queue.order[index - 1] }
        return repeatMode == .all ? queue.order.last : nil
    }

    public var nextEntry: Queue.Entry? {
        queue.upcoming.first ?? (repeatMode == .all ? queue.order.first : nil)
    }

    public func seek(to seconds: TimeInterval) {
        guard track != nil else { return }
        let target = min(max(seconds, 0), max(duration, 0))
        defer { scheduleSave() }
        if needsReload {
            reanchor(at: target)
            return
        }
        if status == .playing { status = .loading }
        lastTick = nil
        send { await $0.seek(to: target) }
        reanchor(at: target)
    }

    public func stop() {
        queue.removeAll()
        halt()
        saveQueueNow(toServer: false)
    }

    public func setVolume(_ value: Double) {
        volume = min(max(value, 0), 1)
        defaults.set(volume, forKey: SettingsKey.volume)
        let gain = Self.gain(volume)
        commands.yield { await $0.setVolume(gain) }
    }

    private static func gain(_ volume: Double) -> Float { Float(volume * volume) }

    public func setShuffled(_ shuffled: Bool) {
        queue.setShuffled(shuffled)
        defaults.set(shuffled, forKey: SettingsKey.shuffle)
        planNext()
        scheduleSave()
    }

    public func setRepeatMode(_ mode: Queue.RepeatMode) {
        queue.repeatMode = mode
        defaults.set(mode.rawValue, forKey: SettingsKey.repeatMode)
        planNext()
        scheduleSave()
    }

    public func setEqualizer(_ value: Equalizer) {
        guard value != equalizer else { return }
        equalizer = value
        defaults.set(try? JSONEncoder().encode(value), forKey: SettingsKey.equalizer)
        commands.yield { await $0.setEqualizer(value) }
    }

    public func playbackSettingsChanged() {
        if let track {
            let (gain, token) = (gain(for: track), token)
            commands.yield { await $0.setGain(gain, token: token) }
        }
        if let preloaded {
            let (gain, token) = (gain(for: preloaded.row), preloaded.token)
            commands.yield { await $0.setGain(gain, token: token) }
        }
        planNext()
    }

    public func cycleRepeatMode() {
        switch queue.repeatMode {
        case .off: setRepeatMode(.all)
        case .all: setRepeatMode(.one)
        case .one: setRepeatMode(.off)
        }
    }

    // MARK: - Queue

    public func playNext(_ trackIDs: [String]) {
        guard !trackIDs.isEmpty else { return }
        if track == nil {
            play(trackIDs: trackIDs, startAt: 0)
        } else {
            queue.insertNext(trackIDs)
            planNext()
            scheduleSave()
            notices.post(.addedToQueue(count: trackIDs.count, placement: .next))
        }
    }

    public func enqueue(_ trackIDs: [String]) {
        guard !trackIDs.isEmpty else { return }
        if track == nil {
            play(trackIDs: trackIDs, startAt: 0)
        } else {
            queue.append(trackIDs)
            planNext()
            scheduleSave()
            notices.post(.addedToQueue(count: trackIDs.count, placement: .later))
        }
    }

    public func jump(to entryID: Int) {
        guard let entry = queue.jump(to: entryID) else { return }
        start(entry, playing: true)
    }

    public func removeFromQueue(_ entryIDs: Set<Int>) {
        queue.remove(entryIDs)
        planNext()
        scheduleSave()
    }

    public func clearUpcoming() {
        queue.removeUpcoming()
        planNext()
        scheduleSave()
    }

    // MARK: - Loading

    private func startFromVisibleList() {
        if let list = startList?(), !list.trackIDs.isEmpty {
            play(trackIDs: list.trackIDs, startAt: list.start)
            return
        }
        let tracks = content.tracks
        Task {
            let ids = await Self.libraryOrder(tracks)
            if status == .stopped { play(trackIDs: ids) }
        }
    }

    @concurrent
    private nonisolated static func libraryOrder(_ tracks: [TrackRow]) async -> [String] {
        tracks.sorted(using: TrackSort(.albumArtist)).map(\.id)
    }

    private func send(_ command: @escaping @Sendable (AudioPlayer) async -> Void) {
        epoch += 1
        commands.yield(command)
    }

    private func start(_ entry: Queue.Entry?, playing: Bool) {
        guard let entry else {
            stop()
            return
        }
        guard let row = content.rows(for: [entry.trackID]).first else {
            skipAfterFailure(playing: playing)
            return
        }
        if playing { radio?.stop() }
        if restoreState != .closed { restoreState = .done }
        if let preloaded, preloaded.entry == entry, preloaded.row.id == row.id {
            token = preloaded.token
            isTranscoded = preloaded.isTranscoded
        } else {
            token = newToken()
            isTranscoded = Self.needsTranscoding(row)
        }
        track = row
        needsReload = false
        downloaded = nil
        status = playing ? .loading : .paused
        startedAt = Date()
        listened = .zero
        lastTick = nil
        didSubmit = false
        load(row, at: 0, playing: playing)
        reanchor(at: 0)
        if playing { announce(row) }
        queueDidChangeTrack()
    }

    private func newToken() -> Int {
        lastToken += 1
        return lastToken
    }

    private static func needsTranscoding(_ row: TrackRow) -> Bool {
        !AudioFormats.isPlayable(fileExtension: row.suffix) && !AppProfile.assumedPlayable.contains(row.suffix.lowercased())
    }

    private func item(for row: TrackRow, transcoded: Bool) -> AudioPlayer.Item {
        if !transcoded, let file = localFile?(row.id), FileManager.default.isReadableFile(atPath: file.path) {
            return AudioPlayer.Item(source: .file(file), fileExtension: row.suffix, gain: gain(for: row))
        }
        let request = StreamRequest.plan(needsTranscoding: transcoded, bitRate: row.bitRate, limit: streamingLimit)
        let url = client.streamURL(songID: row.id, request: request)
        return AudioPlayer.Item(
            source: .remote(URLRequest(url: url)),
            fileExtension: request.isTranscoded ? StreamRequest.transcodedFormat : row.suffix, gain: gain(for: row)
        )
    }

    private var streamingLimit: Int? {
        #if os(iOS)
        let key = isOnExpensiveNetwork ? SettingsKey.streamingQualityCellular : SettingsKey.streamingQuality
        #else
        let key = SettingsKey.streamingQuality
        #endif
        return StreamingQuality(storedValue: defaults.integer(forKey: key)).maxBitRate
    }

    private func gain(for row: TrackRow) -> Float {
        let mode = defaults.string(forKey: SettingsKey.volumeAdjustment).flatMap(VolumeAdjustment.Mode.init) ?? .off
        return VolumeAdjustment.factor(
            mode: mode, trackGain: row.trackGain, albumGain: row.albumGain, trackPeak: row.trackPeak, albumPeak: row.albumPeak
        )
    }

    private func load(_ row: TrackRow, at position: TimeInterval, playing: Bool) {
        let item = item(for: row, transcoded: isTranscoded)
        let token = token
        preloaded = nil
        announced = [:]
        unpreloadable = nil
        Self.log.info("Loading “\(row.title)” (\(row.suffix, privacy: .public)\(self.isTranscoded ? ", transcoded to mp3" : "", privacy: .public))")
        send { await $0.load(item, token: token, at: position, playing: playing) }
    }

    private func halt() {
        token = newToken()
        preloaded = nil
        announced = [:]
        unpreloadable = nil
        track = nil
        needsReload = false
        downloaded = nil
        status = .stopped
        send { await $0.stop() }
        reanchor(at: 0)
    }

    private func giveUp() {
        let current = position(at: Date())
        token = newToken()
        preloaded = nil
        announced = [:]
        unpreloadable = nil
        needsReload = true
        downloaded = nil
        status = track == nil ? .stopped : .paused
        lastTick = nil
        send { await $0.stop() }
        reanchor(at: current)
    }

    // MARK: - Player Events

    private func handle(_ event: AudioPlayer.Event) {
        switch event {
        case .changed:
            poll()

        case .finished(let finished):
            guard finished == token, let track else { return }
            listened += .seconds(0.5)
            submitIfListened(track)
            consecutiveFailures = 0
            let wasPaused = status == .paused
            start(queue.advance(manually: false), playing: !wasPaused)

        case .advanced(let advanced):
            advance(to: advanced)

        case .failed(let failed, let failure):
            if let next = preloaded, failed == next.token {
                preloaded = nil
                if failure.isUnsupportedFormat, !next.isTranscoded {
                    preload(next.entry, next.row, transition: next.transition, transcoded: true)
                } else {
                    Self.log.error("Preloading “\(next.row.title)” failed: \(failure.message, privacy: .public)")
                    unpreloadable = next.entry
                }
                return
            }
            guard failed == token, let track else { return }
            if failure.isUnsupportedFormat, !isTranscoded {
                Self.log.info("“\(track.title)” can't be read directly, second attempt transcoded")
                isTranscoded = true
                load(track, at: position(at: Date()), playing: status != .paused)
                return
            }
            Self.log.error("“\(track.title)” not playable: \(failure.message, privacy: .public)")
            notices.post(.playback(failure, title: track.title))
            skipAfterFailure(playing: status != .paused)
        }
    }

    // MARK: - The Next Track

    private func planNext() {
        guard let track, status != .stopped, !needsReload else { return }
        let fade = defaults.bool(forKey: SettingsKey.crossfade)
            ? min(max(defaults.double(forKey: SettingsKey.crossfadeSeconds), 1), 12) : 0
        let isDue = duration <= 0 || duration - position(at: Date()) <= Self.preloadLead + fade
        guard isDue || preloaded != nil else { return }

        var peek = queue
        let entry = peek.peekNext()
        if peek != queue { queue = peek }
        guard let entry, entry != unpreloadable, let row = content.rows(for: [entry.trackID]).first else {
            if preloaded != nil {
                preloaded = nil
                commands.yield { await $0.setNext(nil, token: 0) }
            }
            return
        }
        let transition: AudioPlayer.Transition = fade > 0 && !Self.continuesAlbum(track, row) ? .crossfade(fade) : .gapless
        if let preloaded, preloaded.entry == entry, preloaded.row.id == row.id, preloaded.transition == transition { return }
        preload(entry, row, transition: transition, transcoded: Self.needsTranscoding(row))
    }

    private func preload(_ entry: Queue.Entry, _ row: TrackRow, transition: AudioPlayer.Transition, transcoded: Bool) {
        let next = Preloaded(token: newToken(), entry: entry, row: row, isTranscoded: transcoded, transition: transition)
        preloaded = next
        announced[next.token] = next
        let item = item(for: row, transcoded: transcoded)
        let kind = if case .crossfade(let seconds) = transition { "crossfade \(Int(seconds)) s" } else { "gapless" }
        Self.log.info("Up next “\(row.title)” (\(kind, privacy: .public), gain \(item.gain, format: .fixed(precision: 3))\(transcoded ? ", transcoded to mp3" : "", privacy: .public))")
        commands.yield { await $0.setNext(item, token: next.token, transition: transition) }
    }

    private static func continuesAlbum(_ current: TrackRow, _ next: TrackRow) -> Bool {
        guard let album = current.albumID, album == next.albumID else { return false }
        if next.discNumber == current.discNumber { return next.trackNumber == current.trackNumber + 1 }
        return next.discNumber == current.discNumber + 1 && next.trackNumber <= 1
    }

    private func advance(to advanced: Int) {
        guard let next = announced[advanced], let previous = track else { return }
        announced = [:]
        if preloaded?.token == advanced { preloaded = nil }
        listened += .seconds(0.5)
        submitIfListened(previous)
        consecutiveFailures = 0

        var peek = queue
        if peek.peekNext() == next.entry {
            queue.advance(manually: false)
        } else if queue.jump(to: next.entry.id) == nil {
            start(queue.advance(manually: false), playing: status != .paused)
            return
        }
        let ended = position(at: Date())
        Self.log.info("Seamless transition to “\(next.row.title)” after \(ended, format: .fixed(precision: 1)) s")
        token = next.token
        track = next.row
        isTranscoded = next.isTranscoded
        unpreloadable = nil
        downloaded = nil
        startedAt = Date()
        listened = .zero
        lastTick = nil
        didSubmit = false
        epoch += 1
        reanchor(at: 0)
        announce(next.row)
        queueDidChangeTrack()
        poll()
    }

    private func skipAfterFailure(playing: Bool) {
        consecutiveFailures += 1
        if consecutiveFailures >= 3 || !queue.hasNext {
            if consecutiveFailures >= 3 {
                notices.post(.playbackStopped)
            }
            giveUp()
        } else {
            start(queue.advance(manually: true), playing: playing)
        }
    }

    private func poll() {
        guard status != .stopped else { return }
        let epoch = epoch
        commands.yield { [weak self] player in
            let snapshot = await player.snapshot()
            await self?.apply(snapshot, epoch: epoch)
        }
    }

    private func apply(_ snapshot: AudioPlayer.Snapshot, epoch: Int) {
        guard epoch == self.epoch, snapshot.token == token, let track, status != .stopped else { return }
        let now = ContinuousClock.now
        let previous = status
        switch snapshot.phase {
        case .playing:
            if status != .playing { status = .playing }
            consecutiveFailures = 0
            if let lastTick { listened += min(now - lastTick, Self.reconcileInterval + .seconds(1)) }
            lastTick = now
        case .loading:
            if status != .loading { status = .loading }
            lastTick = nil
        case .paused:
            if status != .paused { status = .paused }
            lastTick = nil
        case .idle:
            lastTick = nil
        }
        if downloaded != snapshot.downloaded { downloaded = snapshot.downloaded }
        let date = Date()
        let rate: Double = status == .playing ? 1 : 0
        let tolerance = status == .paused ? 0.05 : Self.driftTolerance
        if status != previous
            || positionAnchor.needsUpdate(actual: snapshot.position, rate: rate, at: date, tolerance: tolerance) {
            reanchor(at: snapshot.position, date: date)
        }
        submitIfListened(track)
        planNext()
        if status == .playing { scheduleSave() }

        guard AppProfile.logsAudio else { return }
        let peak = snapshot.peak ?? 0
        if now - lastPeakAt >= .milliseconds(220) { quietestPeak = min(quietestPeak, peak) }
        lastPeakAt = now
        if now - lastLog >= .seconds(1) {
            lastLog = now
            let loaded = snapshot.downloaded.map { "\(Int($0 * 100)) %" } ?? "?"
            Self.log.info(
                "State: \(String(describing: self.status), privacy: .public) \(snapshot.position, format: .fixed(precision: 1)) s, level \(peak, format: .fixed(precision: 3)), quietest \(self.quietestPeak, format: .fixed(precision: 3)), downloaded \(loaded, privacy: .public), “\(track.title)”"
            )
            quietestPeak = 1
        }
    }

    // MARK: - Reporting to Navidrome

    private func announce(_ row: TrackRow) {
        guard AppProfile.demoTrackCount == nil else { return }
        let client = client
        Task {
            do {
                try await client.scrobble(songID: row.id, submission: false)
            } catch {
                Self.log.error("“Now playing” not reported: \(String(describing: error), privacy: .public)")
            }
        }
    }

    private func submitIfListened(_ row: TrackRow) {
        guard !didSubmit else { return }
        let threshold = row.duration > 0 ? min(Double(row.duration) / 2, 240) : 240
        guard listened >= .seconds(threshold) else { return }
        didSubmit = true
        let (client, library, content, scrobbles, startedAt) = (client, library, content, scrobbles, startedAt)
        content.recordPlay(trackID: row.id, at: startedAt)
        Task {
            do {
                try await library.recordPlay(trackID: row.id, at: startedAt)
            } catch {
                Self.log.error("Play not counted: \(String(describing: error), privacy: .public)")
            }
            guard AppProfile.demoTrackCount == nil else { return }
            let sent = await scrobbles.submit(trackID: row.id, playedAt: startedAt, using: client)
            if !sent { Self.log.info("Play queued, the server is currently unreachable") }
        }
    }

    public func flushPendingScrobbles() {
        guard AppProfile.demoTrackCount == nil else { return }
        let (client, scrobbles) = (client, scrobbles)
        Task { await scrobbles.flush(using: client) }
    }

    // MARK: - Keeping the Queue

    public func restoreQueue() {
        guard restoreState == .pending else { return }
        guard track == nil, status == .stopped, queue.isEmpty else {
            restoreState = .done
            return
        }
        guard content.isLoaded, !content.tracks.isEmpty else { return }
        restoreState = .running
        let (file, client) = (queueFile, client)
        Task {
            let local = await Self.read(file)
            guard restoreState == .running else { return }
            if let local, let kept = restorable(local) { applyRestored(kept) }
            guard AppProfile.demoTrackCount == nil else {
                restoreState = .done
                return
            }
            let (restoredQueue, restoredPosition) = (queue, position)
            do {
                let server = try await client.playQueue()
                guard restoreState == .running else { return }
                restoreState = .done
                guard let server, QueueSnapshot.prefersServer(
                    local: local, serverChanged: server.changed, serverChangedBy: server.changedBy,
                    serverHasTracks: !server.songs.isEmpty, clientName: client.configuration.clientName
                ) else { return }
                guard queue == restoredQueue, position == restoredPosition, !isPlaying else { return }
                let snapshot = QueueSnapshot(server: server, isShuffled: queue.isShuffled, repeatMode: queue.repeatMode.rawValue)
                guard let kept = restorable(snapshot) else { return }
                Self.log.info("Play queue continued from the server (\(kept.trackIDs.count) tracks)")
                applyRestored(kept)
                scheduleSave()
            } catch {
                if restoreState == .running { restoreState = .done }
                Self.log.error("Play queue not read from the server: \(String(describing: error), privacy: .public)")
            }
        }
    }

    private func restorable(_ snapshot: QueueSnapshot) -> QueueSnapshot? {
        snapshot.keeping { content.row(for: $0) != nil }
    }

    private func applyRestored(_ snapshot: QueueSnapshot) {
        queue.restore(
            order: snapshot.trackIDs, source: snapshot.sourceTrackIDs, currentIndex: snapshot.currentIndex,
            shuffled: snapshot.isShuffled
        )
        queue.repeatMode = Queue.RepeatMode(rawValue: snapshot.repeatMode) ?? queue.repeatMode
        defaults.set(queue.isShuffled, forKey: SettingsKey.shuffle)
        defaults.set(queue.repeatMode.rawValue, forKey: SettingsKey.repeatMode)
        guard let entry = queue.current, let row = content.row(for: entry.trackID) else { return }
        token = newToken()
        preloaded = nil
        announced = [:]
        unpreloadable = nil
        isTranscoded = Self.needsTranscoding(row)
        track = row
        needsReload = true
        downloaded = nil
        status = .paused
        listened = .zero
        lastTick = nil
        didSubmit = false
        let length = Double(row.duration)
        reanchor(at: length > 0 ? min(max(snapshot.position, 0), length) : max(snapshot.position, 0))
    }

    private func queueSnapshot() -> QueueSnapshot {
        QueueSnapshot(
            trackIDs: queue.order.map(\.trackID),
            sourceTrackIDs: queue.isShuffled ? queue.sourceOrder.map(\.trackID) : nil,
            currentIndex: queue.currentIndex,
            position: track == nil ? 0 : position(at: Date()),
            isShuffled: queue.isShuffled, repeatMode: queue.repeatMode.rawValue, savedAt: Date()
        )
    }

    private func scheduleSave() {
        guard restoreState == .done, saveTask == nil else { return }
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: Self.saveDelay)
            guard !Task.isCancelled, let self else { return }
            self.saveTask = nil
            self.writeQueue()
        }
    }

    private func queueDidChangeTrack() {
        scheduleSave()
        scheduleServerSave(immediately: false)
    }

    private func saveQueueNow(toServer: Bool) {
        saveTask?.cancel()
        saveTask = nil
        guard restoreState == .done else { return }
        writeQueue()
        if toServer { scheduleServerSave(immediately: true) }
    }

    public func saveQueueNow() {
        saveTask?.cancel()
        saveTask = nil
        guard restoreState == .done else { return }
        if !queueFile.save(queueSnapshot()) { Self.log.error("Play queue not saved") }
        scheduleServerSave(immediately: true)
    }

    private func writeQueue() {
        let snapshot = queueSnapshot()
        let file = queueFile
        let previous = writeTask
        writeTask = Task {
            await previous?.value
            let saved = await Self.write(snapshot, to: file)
            if !saved { Self.log.error("Play queue not saved") }
        }
    }

    @concurrent
    private nonisolated static func write(_ snapshot: QueueSnapshot, to file: QueueSnapshotFile) async -> Bool {
        file.save(snapshot)
    }

    @concurrent
    private nonisolated static func read(_ file: QueueSnapshotFile) async -> QueueSnapshot? {
        file.load()
    }

    private func scheduleServerSave(immediately: Bool) {
        guard restoreState == .done, AppProfile.demoTrackCount == nil else { return }
        serverSaveTask?.cancel()
        let captured = immediately ? queueSnapshot() : nil
        let client = client
        serverSaveTask = Task { [weak self] in
            var snapshot = captured
            if snapshot == nil {
                try? await Task.sleep(for: Self.serverSaveDelay)
                guard !Task.isCancelled else { return }
                snapshot = self?.queueSnapshot()
            }
            guard let snapshot, !snapshot.isEmpty else { return }
            let window = snapshot.serverWindow(limit: Self.serverQueueLimit)
            do {
                try await client.savePlayQueue(
                    songIDs: window.trackIDs, currentSongID: window.currentTrackID,
                    positionMilliseconds: Int(snapshot.position * 1000)
                )
            } catch is CancellationError {
            } catch {
                Self.log.error("Play queue not saved on the server: \(String(describing: error), privacy: .public)")
            }
        }
    }

    // MARK: - Radio

    public func radioDidStop() {
        publish()
    }

    // MARK: - Media Keys and Control Center

    private func reanchor(at newPosition: TimeInterval, date: Date = Date()) {
        positionAnchor = PositionAnchor(position: newPosition, date: date, rate: status == .playing ? 1 : 0)
        if position != newPosition { position = newPosition }
        publish()
    }

    private func publish() {
        if let radio, radio.isActive { return }
        nowPlaying?.update(track: track, status: status, position: position(at: Date()))
    }

    private func handle(_ command: NowPlayingCenter.Command) {
        if let radio, radio.isActive {
            radio.handle(command)
            return
        }
        switch command {
        case .play: resume()
        case .pause: pause()
        case .toggle: togglePlayPause()
        case .next: next()
        case .previous: previous()
        case .seek(let seconds): seek(to: seconds)
        }
    }
}

