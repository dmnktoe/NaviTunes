import AudioEngine
import Foundation
import LibraryStore
import NavidromeKit
import Observation
import OSLog

/// Playback as the app sees it: what is playing, at which position, what comes next.
///
/// Connects the queue (`PlayQueue`) with the player (`AudioPlayer`): the queue decides which track is
/// loaded and the player plays it. Shortly before a track ends, it tells the player the next one so it
/// follows gaplessly or crossfades. It also reports plays to Navidrome.
@Observable
public final class Playback {
    public enum Status: Equatable {
        case stopped
        /// Should be playing, but there's no sound yet (track loading, seeking, slow network).
        case loading
        case playing
        case paused
    }

    /// Navidrome has its own type of the same name (the queue saved on the server).
    public typealias Queue = AudioEngine.PlayQueue

    private static let log = Logger(subsystem: AppProfile.bundleID, category: "Playback")

    public private(set) var status: Status = .stopped
    /// The loaded track, otherwise `nil`.
    public private(set) var track: TrackRow?
    /// Seconds since the start of the track.
    public private(set) var position: TimeInterval = 0
    /// Fraction of the track that has already been downloaded; `nil` if unknown.
    public private(set) var downloaded: Double?
    public private(set) var queue = Queue()
    /// Short message for the LCD when a track couldn't be played. Disappears by itself.
    public private(set) var notice: String?
    /// Position of the volume slider, 0 to 1.
    public private(set) var volume: Double
    public private(set) var equalizer: Equalizer

    /// What “Play” starts while nothing is playing: the tracks of the visible list and, if one is
    /// selected, its place in it.
    @ObservationIgnored public var startList: (() -> (trackIDs: [String], start: Int?))?
    /// The internet radio, which plays outside the queue. Starting library playback stops it; while a
    /// station is active, Now Playing and the media keys belong to it. Set by `RadioPlayer`.
    @ObservationIgnored public weak var radio: RadioPlayer?
    /// The file of a downloaded track on the device, if there is one. Such tracks play from it.
    @ObservationIgnored public var localFile: (@Sendable (String) -> URL?)?

    /// The button shows “Pause”: something is playing or about to play.
    public var isPlaying: Bool { status == .playing || status == .loading }
    public var duration: TimeInterval { Double(track?.duration ?? 0) }
    public var isShuffled: Bool { queue.isShuffled }
    public var repeatMode: Queue.RepeatMode { queue.repeatMode }

    private let client: SubsonicClient
    private let library: Library
    private let content: LibraryContent
    private let defaults: UserDefaults
    private let player = AudioPlayer()
    private let commands: AsyncStream<@Sendable (AudioPlayer) async -> Void>.Continuation
    @ObservationIgnored private var nowPlaying: NowPlayingCenter?
    @ObservationIgnored private var publishedPosition: TimeInterval = 0
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []

    /// Identifier of the loaded track towards the player; events about older ones no longer count.
    @ObservationIgnored private var token = 0
    @ObservationIgnored private var lastToken = 0

    /// A track the player already knows as the next one and is loading.
    private struct Preloaded {
        var token: Int
        var entry: Queue.Entry
        var row: TrackRow
        var isTranscoded: Bool
        var transition: AudioPlayer.Transition
    }

    /// This many seconds before the end (plus the crossfade) the player learns the next track.
    private static let preloadLead: TimeInterval = 30
    @ObservationIgnored private var preloaded: Preloaded?
    /// Everything announced to the player since the last load, by identifier.
    @ObservationIgnored private var announced: [Int: Preloaded] = [:]
    /// Queue entry whose preloading failed. The error shows when the track's turn comes.
    @ObservationIgnored private var unpreloadable: Queue.Entry?
    @ObservationIgnored private var quietestPeak: Float = 1
    @ObservationIgnored private var lastPeakAt = ContinuousClock.now
    /// Increments with every command to the player. A state queried before that is outdated.
    @ObservationIgnored private var epoch = 0
    @ObservationIgnored private var isTranscoded = false
    @ObservationIgnored private var consecutiveFailures = 0
    /// Stopped after several failures in a row: the player has nothing loaded, “Play” reloads.
    @ObservationIgnored private var needsReload = false
    /// Played tracks the server doesn't know about yet.
    private let scrobbles: ScrobbleBacklog
    @ObservationIgnored private var noticeSerial = 0

    // Reporting to Navidrome
    @ObservationIgnored private var startedAt = Date()
    @ObservationIgnored private var listened: Duration = .zero
    @ObservationIgnored private var lastTick: ContinuousClock.Instant?
    @ObservationIgnored private var didSubmit = false
    @ObservationIgnored private var lastLog = ContinuousClock.now

    public init(client: SubsonicClient, library: Library, content: LibraryContent, covers: CoverArtCache, defaults: UserDefaults = AppProfile.defaults) {
        self.client = client
        self.library = library
        self.content = content
        self.defaults = defaults
        scrobbles = ScrobbleBacklog(location: library.location)
        // Commands go to the player one after another, in the order they were given.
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
        tasks.append(Task {
            for await command in stream { await command(player) }
        })
        tasks.append(Task { [weak self] in
            for await event in player.events { self?.handle(event) }
        })
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self else { return }
                self.poll()
            }
        })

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
    }

    /// Ends playback and background work (when signing out).
    public func shutdown() {
        radio?.stop()
        stop()
        nowPlaying?.unregister()
        nowPlaying = nil
        commands.finish()
        for task in tasks.dropFirst() { task.cancel() }
        tasks = []
    }

    // MARK: - Controls

    /// Replaces the queue and starts playing.
    /// - Parameter index: this track first; `nil` starts at the beginning (with any track when shuffling).
    public func play(trackIDs: [String], startAt index: Int? = nil) {
        guard !trackIDs.isEmpty else { return }
        queue.replace(with: trackIDs, startAt: index)
        consecutiveFailures = 0
        start(queue.current, playing: true)
    }

    /// All tracks of an album in its order.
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
        status = .paused
        send { await $0.pause() }
        publish()
    }

    public func resume() {
        guard let track, status == .paused else {
            if status == .stopped { startFromVisibleList() }
            return
        }
        radio?.stop()
        status = .loading
        lastTick = nil
        if needsReload {
            // After giving up the player has nothing left: reload at the same position.
            needsReload = false
            consecutiveFailures = 0
            token = newToken()
            load(track, at: position, playing: true)
        } else {
            send { await $0.resume() }
        }
        publish()
    }

    /// Next track. When paused, playback stays paused.
    public func next() {
        guard track != nil else { return }
        start(queue.advance(manually: true), playing: status != .paused)
    }

    /// To the start of the track; at the very beginning to the previous track.
    public func previous() {
        guard track != nil else { return }
        if position > 3 {
            seek(to: 0)
        } else {
            start(queue.goBack(), playing: status != .paused)
        }
    }

    public func seek(to seconds: TimeInterval) {
        guard track != nil else { return }
        let target = min(max(seconds, 0), max(duration, 0))
        position = target
        // Nothing loaded: the position applies at the next start.
        if needsReload {
            publish()
            return
        }
        if status == .playing { status = .loading }
        lastTick = nil
        send { await $0.seek(to: target) }
        publish()
    }

    /// Stops playback and clears the queue.
    public func stop() {
        queue.removeAll()
        halt()
    }

    public func setVolume(_ value: Double) {
        volume = min(max(value, 0), 1)
        defaults.set(volume, forKey: SettingsKey.volume)
        let gain = Self.gain(volume)
        commands.yield { await $0.setVolume(gain) }
    }

    /// The slider is quadratic, so the middle roughly corresponds to “half as loud”.
    private static func gain(_ volume: Double) -> Float { Float(volume * volume) }

    public func setShuffled(_ shuffled: Bool) {
        queue.setShuffled(shuffled)
        defaults.set(shuffled, forKey: SettingsKey.shuffle)
        planNext()
    }

    public func setRepeatMode(_ mode: Queue.RepeatMode) {
        queue.repeatMode = mode
        defaults.set(mode.rawValue, forKey: SettingsKey.repeatMode)
        planNext()
    }

    public func setEqualizer(_ value: Equalizer) {
        guard value != equalizer else { return }
        equalizer = value
        defaults.set(try? JSONEncoder().encode(value), forKey: SettingsKey.equalizer)
        commands.yield { await $0.setEqualizer(value) }
    }

    /// Crossfade or volume adjustment was changed in the settings.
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

    /// Off → All → One → Off, like the button in iTunes.
    public func cycleRepeatMode() {
        switch queue.repeatMode {
        case .off: setRepeatMode(.all)
        case .all: setRepeatMode(.one)
        case .one: setRepeatMode(.off)
        }
    }

    // MARK: - Queue

    /// Plays the tracks right after the current one. If nothing is playing, they start immediately.
    public func playNext(_ trackIDs: [String]) {
        guard !trackIDs.isEmpty else { return }
        if track == nil {
            play(trackIDs: trackIDs, startAt: 0)
        } else {
            queue.insertNext(trackIDs)
            planNext()
        }
    }

    /// Appends the tracks to the end of the queue. If nothing is playing, they start immediately.
    public func enqueue(_ trackIDs: [String]) {
        guard !trackIDs.isEmpty else { return }
        if track == nil {
            play(trackIDs: trackIDs, startAt: 0)
        } else {
            queue.append(trackIDs)
            planNext()
        }
    }

    public func jump(to entryID: Int) {
        guard let entry = queue.jump(to: entryID) else { return }
        start(entry, playing: true)
    }

    public func removeFromQueue(_ entryIDs: Set<Int>) {
        queue.remove(entryIDs)
        planNext()
    }

    public func clearUpcoming() {
        queue.removeUpcoming()
        planNext()
    }

    // MARK: - Loading

    private func startFromVisibleList() {
        if let list = startList?(), !list.trackIDs.isEmpty {
            play(trackIDs: list.trackIDs, startAt: list.start)
            return
        }
        // No list visible: the whole library, artist by artist and album by album.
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

    /// Loads the track at this queue entry; `nil` stops playback.
    private func start(_ entry: Queue.Entry?, playing: Bool) {
        guard let entry else {
            stop()
            return
        }
        guard let row = content.rows(for: [entry.trackID]).first else {
            // The track no longer exists in the library.
            skipAfterFailure(playing: playing)
            return
        }
        if playing { radio?.stop() }
        if let preloaded, preloaded.entry == entry, preloaded.row.id == row.id {
            // The player is already loading this track: with the same identifier it carries on with it.
            token = preloaded.token
            isTranscoded = preloaded.isTranscoded
        } else {
            token = newToken()
            isTranscoded = Self.needsTranscoding(row)
        }
        track = row
        needsReload = false
        position = 0
        downloaded = nil
        status = playing ? .loading : .paused
        startedAt = Date()
        listened = .zero
        lastTick = nil
        didSubmit = false
        load(row, at: 0, playing: playing)
        publish()
        if playing { announce(row) }
    }

    private func newToken() -> Int {
        lastToken += 1
        return lastToken
    }

    /// What macOS can't read by itself, the server transcodes.
    private static func needsTranscoding(_ row: TrackRow) -> Bool {
        !AudioFormats.isPlayable(fileExtension: row.suffix) && !AppProfile.assumedPlayable.contains(row.suffix.lowercased())
    }

    private func item(for row: TrackRow, transcoded: Bool) -> AudioPlayer.Item {
        // A downloaded original plays without the network; an unreadable file streams instead.
        if !transcoded, let file = localFile?(row.id), FileManager.default.isReadableFile(atPath: file.path) {
            return AudioPlayer.Item(source: .file(file), fileExtension: row.suffix, gain: gain(for: row))
        }
        let url = transcoded
            ? client.streamURL(songID: row.id, format: .transcoded("mp3"), maxBitRate: 320)
            : client.streamURL(songID: row.id, format: .original)
        return AudioPlayer.Item(
            source: .remote(URLRequest(url: url)), fileExtension: transcoded ? "mp3" : row.suffix, gain: gain(for: row)
        )
    }

    /// Gain of the track according to the volume adjustment setting.
    private func gain(for row: TrackRow) -> Float {
        let mode = defaults.string(forKey: SettingsKey.volumeAdjustment).flatMap(VolumeAdjustment.Mode.init) ?? .off
        return VolumeAdjustment.factor(
            mode: mode, trackGain: row.trackGain, albumGain: row.albumGain, trackPeak: row.trackPeak, albumPeak: row.albumPeak
        )
    }

    private func load(_ row: TrackRow, at position: TimeInterval, playing: Bool) {
        let item = item(for: row, transcoded: isTranscoded)
        let token = token
        // Loading makes the player forget what was announced to it as next.
        preloaded = nil
        announced = [:]
        unpreloadable = nil
        Self.log.info("Loading “\(row.title)” (\(row.suffix, privacy: .public)\(self.isTranscoded ? ", transcoded to mp3" : "", privacy: .public))")
        send { await $0.load(item, token: token, at: position, playing: playing) }
    }

    /// Stops the player but keeps the queue.
    private func halt() {
        token = newToken()
        preloaded = nil
        announced = [:]
        unpreloadable = nil
        track = nil
        needsReload = false
        position = 0
        downloaded = nil
        status = .stopped
        send { await $0.stop() }
        publish()
    }

    /// Stops after failures without forgetting anything: queue, track and position stay, and “Play”
    /// tries again from there (for example once the connection is back).
    private func giveUp() {
        token = newToken()
        preloaded = nil
        announced = [:]
        unpreloadable = nil
        needsReload = true
        downloaded = nil
        status = track == nil ? .stopped : .paused
        lastTick = nil
        send { await $0.stop() }
        publish()
    }

    // MARK: - Player Events

    private func handle(_ event: AudioPlayer.Event) {
        switch event {
        case .changed:
            poll()

        case .finished(let finished):
            guard finished == token, let track else { return }
            // Played to the end: always counts.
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
                // The extension promised more than macOS can do: same position again, transcoded by the server.
                Self.log.info("“\(track.title)” can't be read directly, second attempt transcoded")
                isTranscoded = true
                load(track, at: position, playing: status != .paused)
                return
            }
            Self.log.error("“\(track.title)” not playable: \(failure.message, privacy: .public)")
            show(notice: String(localized: "“\(track.title)” can’t be played. \(failure.message)"))
            skipAfterFailure(playing: status != .paused)
        }
    }

    // MARK: - The Next Track

    /// Tells the player in good time before the end what comes next, and keeps that up to date when the
    /// queue or the settings change.
    private func planNext() {
        guard let track, status != .stopped else { return }
        let fade = defaults.bool(forKey: SettingsKey.crossfade)
            ? min(max(defaults.double(forKey: SettingsKey.crossfadeSeconds), 1), 12) : 0
        let isDue = duration <= 0 || duration - position <= Self.preloadLead + fade
        guard isDue || preloaded != nil else { return }

        // Peek without advancing. If that settles the order of the next shuffle round, it applies.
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
        // An album that plays through is never crossfaded.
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

    /// `next` is the track that directly follows `current` on the album.
    private static func continuesAlbum(_ current: TrackRow, _ next: TrackRow) -> Bool {
        guard let album = current.albumID, album == next.albumID else { return false }
        if next.discNumber == current.discNumber { return next.trackNumber == current.trackNumber + 1 }
        return next.discNumber == current.discNumber + 1 && next.trackNumber <= 1
    }

    /// The player moved on to the announced track by itself.
    private func advance(to advanced: Int) {
        guard let next = announced[advanced], let previous = track else { return }
        announced = [:]
        if preloaded?.token == advanced { preloaded = nil }
        // Played to the end: always counts.
        listened += .seconds(0.5)
        submitIfListened(previous)
        consecutiveFailures = 0

        var peek = queue
        if peek.peekNext() == next.entry {
            queue.advance(manually: false)
        } else if queue.jump(to: next.entry.id) == nil {
            // The entry no longer exists: what the queue says now applies.
            start(queue.advance(manually: false), playing: status != .paused)
            return
        }
        Self.log.info("Seamless transition to “\(next.row.title)” after \(self.position, format: .fixed(precision: 1)) s")
        token = next.token
        track = next.row
        isTranscoded = next.isTranscoded
        unpreloadable = nil
        position = 0
        downloaded = nil
        startedAt = Date()
        listened = .zero
        lastTick = nil
        didSubmit = false
        epoch += 1
        publish()
        announce(next.row)
        poll()
    }

    /// After a failure playback continues with the next track. If several fail in a row (for example
    /// without a connection) or nothing comes next, playback stops instead of trying the whole queue.
    /// The queue is kept.
    private func skipAfterFailure(playing: Bool) {
        consecutiveFailures += 1
        if consecutiveFailures >= 3 || !queue.hasNext {
            if consecutiveFailures >= 3 {
                show(notice: String(localized: "Playback stopped: several songs in a row couldn’t be played."))
            }
            giveUp()
        } else {
            start(queue.advance(manually: true), playing: playing)
        }
    }

    private func show(notice text: String) {
        noticeSerial += 1
        let serial = noticeSerial
        notice = text
        Task {
            try? await Task.sleep(for: .seconds(8))
            if noticeSerial == serial { notice = nil }
        }
    }

    /// Queries the player's state. The query is queued behind the commands.
    private func poll() {
        guard status != .stopped else { return }
        let epoch = epoch
        commands.yield { [weak self] player in
            let snapshot = await player.snapshot()
            await self?.apply(snapshot, epoch: epoch)
        }
    }

    private func apply(_ snapshot: AudioPlayer.Snapshot, epoch: Int) {
        // A new command arrived since the query: the state is outdated, the next query follows shortly.
        guard epoch == self.epoch, snapshot.token == token, let track, status != .stopped else { return }
        let now = ContinuousClock.now
        let previous = status
        switch snapshot.phase {
        case .playing:
            if status != .playing { status = .playing }
            consecutiveFailures = 0
            if let lastTick { listened += min(now - lastTick, .seconds(1)) }
            lastTick = now
        case .loading:
            if status != .loading { status = .loading }
            lastTick = nil
        case .paused:
            if status != .paused { status = .paused }
            lastTick = nil
        case .idle:
            // Finished or failed; the event for it follows.
            lastTick = nil
        }
        // Only write what changed: every assignment makes all observing views recompute.
        if position != snapshot.position { position = snapshot.position }
        if downloaded != snapshot.downloaded { downloaded = snapshot.downloaded }
        // Time stands still when paused: send the system the exact position in case it was still stale when pausing.
        if status != previous || (status == .paused && abs(position - publishedPosition) > 0.05) { publish() }
        submitIfListened(track)
        planNext()

        guard AppProfile.logsAudio else { return }
        let peak = snapshot.peak ?? 0
        // Two queries in quick succession: the level meter hasn't seen anything new in between.
        if now - lastPeakAt >= .milliseconds(220) { quietestPeak = min(quietestPeak, peak) }
        lastPeakAt = now
        if now - lastLog >= .seconds(1) {
            lastLog = now
            let loaded = snapshot.downloaded.map { "\(Int($0 * 100)) %" } ?? "?"
            // “quietest”: the lowest level of all queries since the last line. A gap would show up here.
            Self.log.info(
                "State: \(String(describing: self.status), privacy: .public) \(snapshot.position, format: .fixed(precision: 1)) s, level \(peak, format: .fixed(precision: 3)), quietest \(self.quietestPeak, format: .fixed(precision: 3)), downloaded \(loaded, privacy: .public), “\(track.title)”"
            )
            quietestPeak = 1
        }
    }

    // MARK: - Reporting to Navidrome

    /// “Now playing”: appears on other devices and in the server's activity.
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

    /// A track counts as played after half its duration, at the latest after four minutes.
    ///
    /// The play is counted on the device right away. It is reported via `ScrobbleBacklog`: without a
    /// connection the play waits and goes out later with its original time.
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
            // Demo data doesn't exist on any server.
            guard AppProfile.demoTrackCount == nil else { return }
            let sent = await scrobbles.submit(trackID: row.id, playedAt: startedAt, using: client)
            if !sent { Self.log.info("Play queued, the server is currently unreachable") }
        }
    }

    /// Reports plays that were held back without a connection (after a successful sync).
    public func flushPendingScrobbles() {
        guard AppProfile.demoTrackCount == nil else { return }
        let (client, scrobbles) = (client, scrobbles)
        Task { await scrobbles.flush(using: client) }
    }

    // MARK: - Radio and Notices

    /// The radio was turned off: Now Playing shows the library again.
    public func radioDidStop() {
        publish()
    }

    /// Shows a short message where playback problems appear (LCD, Now Playing). Disappears by itself.
    public func showNotice(_ text: String) {
        show(notice: text)
    }

    // MARK: - Media Keys and Control Center

    private func publish() {
        publishedPosition = position
        if let radio, radio.isActive { return }
        nowPlaying?.update(track: track, status: status, position: position)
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
