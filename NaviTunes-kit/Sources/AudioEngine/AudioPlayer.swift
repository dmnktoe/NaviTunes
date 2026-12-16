import AudioToolbox
@preconcurrency import AVFoundation
import Foundation
import Synchronization

/// Plays songs through `AVAudioEngine`, gaplessly or with a crossfade.
///
/// The player knows the current song and, if it is told (`setNext`), the next one. Which one that is
/// is decided by whoever uses the player; the player reports through `events` when it has moved on to the
/// next song or reached the end.
///
/// Each song has a `Deck` (download, decoder, buffer). A mixer (`Mixdown`) turns them into one continuous
/// audio stream in the output device's sample rate, which a dedicated thread hands to the player node.
/// Behind it are the equalizer, a peak limiter and the volume.
public actor AudioPlayer {
    public enum Source: Sendable {
        /// From the server; playback starts while it is still loading.
        case remote(URLRequest)
        case file(URL)
        case custom(any AudioByteSource)
    }

    public struct Item: Sendable {
        public var source: Source
        /// File extension as a hint to the format, e.g. `flac`.
        public var fileExtension: String
        /// Gain as a factor (1 = unchanged), for example from `VolumeAdjustment.factor`.
        public var gain: Float

        public init(source: Source, fileExtension: String, gain: Float = 1) {
            self.source = source
            self.fileExtension = fileExtension
            self.gain = gain
        }
    }

    /// How the next song follows the current one.
    public enum Transition: Sendable, Equatable {
        /// Without a pause and without overlap.
        case gapless
        /// The current song fades out over this many seconds while the next one fades in.
        case crossfade(TimeInterval)
    }

    public enum Phase: Sendable, Equatable {
        /// No song loaded, or the loaded one has ended.
        case idle
        /// Should play, but there is no audio yet (song loading, seeking, network too slow).
        case loading
        case playing
        case paused
    }

    public struct Snapshot: Sendable, Equatable {
        /// Identifier of the current song, as passed to `load` or `setNext`.
        public var token: Int?
        public var phase: Phase
        /// Seconds since the start of the song.
        public var position: TimeInterval
        /// Fraction of the song already loaded; `nil` if unknown.
        public var downloaded: Double?
        /// Highest level since the last query (0 to 1), only with `setMetering(true)`.
        public var peak: Float?
    }

    public struct Failure: Sendable, Equatable {
        public var message: String
        /// The format is the problem; a version transcoded by the server might work.
        public var isUnsupportedFormat: Bool
    }

    public enum Event: Sendable, Equatable {
        /// The state has changed; `snapshot()` returns the new one.
        case changed
        /// The song announced with `setNext` is playing now.
        case advanced(token: Int)
        /// The song has ended and none followed.
        case finished(token: Int)
        case failed(token: Int, Failure)
    }

    /// The player's events. For exactly one receiver.
    public nonisolated let events: AsyncStream<Event>

    private let continuation: AsyncStream<Event>.Continuation
    private let session: URLSession
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let equalizerUnit = AVAudioUnitEQ(numberOfBands: Equalizer.frequencies.count)
    /// ReplayGain (up to +24 dB), the equalizer (preamp and bands up to +12 dB each) and a crossfade can push
    /// the signal past full scale; the limiter keeps it from clipping. Apple's defaults leave quieter audio alone.
    private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0
    ))
    private let feeder: Feeder

    private var current: Deck?
    private var next: Deck?
    private var nextTransition: Transition = .gapless
    /// Replaced songs whose remainder is still fading out.
    private var retiring: [Int: Deck] = [:]
    /// Songs the mixer has already used up while their end can still be heard.
    private var exhausted: Set<Int> = []
    /// Counts the restarts (load, seek); signals from before no longer count.
    private var generation = 0
    private var wantsToPlay = false
    /// The node has audio queued.
    private var isAudioReady = false
    private var isFinished = false
    private var lastPosition: TimeInterval = 0
    /// Format of the audio stream; `nil` while the nodes are not connected.
    private var streamFormat: AVAudioFormat?
    private var volume: Float = 1
    private var equalizer = Equalizer()
    private var meter: Meter?
    private var configurationObserver: ObserverToken?
    private var isListening = false

    public static var defaultConfiguration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.default
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 30
        return configuration
    }

    public init(configuration: URLSessionConfiguration = AudioPlayer.defaultConfiguration) {
        session = URLSession(configuration: configuration)
        (events, continuation) = AsyncStream.makeStream(bufferingPolicy: .unbounded)
        feeder = Feeder(node: node)
        engine.attach(node)
        engine.attach(equalizerUnit)
        engine.attach(limiter)
    }

    deinit {
        feeder.cancel()
        for deck in [current, next] + Array(retiring.values) {
            deck?.cancel()
        }
        // The session keeps its tasks and resources until it is invalidated.
        session.invalidateAndCancel()
        if let configurationObserver {
            NotificationCenter.default.removeObserver(configurationObserver.token)
        }
        continuation.finish()
    }

    // MARK: - Control

    /// Loads a song and replaces everything before it.
    /// - Parameters:
    ///   - token: Identifier by which events and `snapshot()` refer to this song. If it is the one of the
    ///     song announced with `setNext`, what has already been loaded for it is reused.
    ///   - position: Start position in seconds.
    ///   - playing: `false` loads the song without starting it.
    public func load(_ item: Item, token: Int, at position: TimeInterval = 0, playing: Bool = true) {
        observeConfigurationChanges()
        listen()
        let start = max(0, position)
        let reused = next.flatMap { $0.token == token && start == 0 ? $0 : nil }

        generation = feeder.flush { node.stop() }
        discardDecks(keeping: reused)
        wantsToPlay = playing
        isAudioReady = false
        isFinished = false
        lastPosition = start

        guard prepareGraph() else {
            reused?.cancel()
            feeder.configure { $0?.reset(main: nil) }
            report(token, String(localized: "The audio output doesn’t accept this format.", bundle: .module))
            return
        }
        let deck: Deck
        if let reused {
            deck = reused
        } else {
            guard let fresh = makeDeck(item, token: token, at: start) else {
                feeder.configure { $0?.reset(main: nil) }
                return
            }
            deck = fresh
        }
        current = deck
        feeder.configure { mixdown in
            // The preloaded deck may already have been tapped: start over from the beginning to be safe.
            if reused != nil { deck.seek(to: 0) }
            mixdown?.reset(main: deck)
        }
        feeder.endFlush()
        feeder.start()
        deck.start()
        continuation.yield(.changed)
    }

    /// Announces what comes after the current song; `nil` withdraws the announcement.
    /// The song is loaded immediately. As soon as it plays, the player reports `.advanced`.
    public func setNext(_ item: Item?, token: Int, transition: Transition = .gapless) {
        guard let current, !isFinished else { return }
        let previous = next
        let deck = item.flatMap { makeDeck($0, token: token, at: 0) }

        // As long as the previous successor hasn't entered the stream yet, swapping it is enough.
        var isReplaced = false
        feeder.configure { mixdown in
            guard let mixdown, previous == nil || mixdown.pendingNextToken == previous?.token else { return }
            mixdown.setNext(deck.map { ($0, transition) })
            isReplaced = true
        }
        previous?.cancel()
        next = deck
        nextTransition = transition
        if !isReplaced {
            // The transition is already mixed but not audible yet: restart at the current position.
            rebuild(current, at: position())
        }
        deck?.start()
        feeder.wake()
    }

    /// Changes the gain of a loaded song. Takes effect after about a second.
    public func setGain(_ gain: Float, token: Int) {
        for deck in [current, next] where deck?.token == token {
            deck?.gain = gain
        }
    }

    public func pause() {
        guard current != nil, !isFinished else { return }
        lastPosition = position()
        wantsToPlay = false
        if node.isPlaying { node.pause() }
        // A running engine keeps the output device awake even when nothing can be heard.
        engine.pause()
        continuation.yield(.changed)
    }

    public func resume() {
        guard current != nil, !isFinished else { return }
        wantsToPlay = true
        if isAudioReady { startNode() }
        continuation.yield(.changed)
    }

    /// Jumps to a position in the current song (seconds).
    public func seek(to seconds: TimeInterval) {
        guard let current else { return }
        rebuild(current, at: max(0, seconds))
        continuation.yield(.changed)
    }

    /// Stops playback and releases all songs.
    public func stop() {
        generation = feeder.flush { node.stop() }
        discardDecks()
        feeder.configure { $0?.reset(main: nil) }
        wantsToPlay = false
        isAudioReady = false
        isFinished = false
        lastPosition = 0
        engine.stop()
        continuation.yield(.changed)
    }

    /// Volume from 0 to 1.
    public func setVolume(_ value: Float) {
        volume = min(max(value, 0), 1)
        engine.mainMixerNode.outputVolume = volume
    }

    public func setEqualizer(_ value: Equalizer) {
        equalizer = value
        equalizer.apply(to: equalizerUnit)
    }

    /// Measures the level after the equalizer and before the volume control. This makes it possible to check
    /// that audio really flows, even when muted.
    public func setMetering(_ enabled: Bool) {
        meter = enabled ? Meter() : nil
        installMeterTap()
    }

    public func snapshot() -> Snapshot {
        let phase: Phase =
            if current == nil || isFinished { .idle }
            else if !wantsToPlay { .paused }
            else if isAudioReady { .playing }
            else { .loading }
        return Snapshot(
            token: current?.token, phase: phase, position: position(),
            downloaded: current?.source.availableFraction, peak: meter?.take()
        )
    }

    // MARK: - Flow

    private func listen() {
        guard !isListening else { return }
        isListening = true
        let signals = feeder.signals
        Task { [weak self] in
            for await signal in signals {
                await self?.handle(signal)
            }
        }
    }

    private func handle(_ signal: Feeder.Signal) {
        switch signal {
        case .ready(let generation):
            guard generation == self.generation, current != nil else { return }
            isAudioReady = true
            if wantsToPlay { startNode() }
            continuation.yield(.changed)

        case .starved(let generation):
            // The buffer ran out before more arrived: pause until `ready` comes again. The node's clock went
            // on counting silence until now; read it before pausing so the feeder can leave that gap out.
            guard generation == self.generation else { return }
            let sampleTime = isAudioReady ? playerSampleTime() : nil
            if node.isPlaying { node.pause() }
            feeder.resumeAfterUnderrun(generation, sampleTime: sampleTime)
            if let sampleTime, let current, let audible = feeder.audible(atSampleTime: sampleTime), audible.token == current.token {
                lastPosition = audible.position
            }
            isAudioReady = false
            continuation.yield(.changed)

        case .advanced(let generation, let token):
            guard generation == self.generation, let following = next, following.token == token else { return }
            if let previous = current {
                if exhausted.remove(previous.token) != nil {
                    previous.cancel()
                } else {
                    retiring[previous.token] = previous
                }
            }
            current = following
            next = nil
            lastPosition = following.startPosition
            continuation.yield(.advanced(token: token))

        case .ended(let generation):
            guard generation == self.generation, let current else { return }
            lastPosition = position()
            self.generation = feeder.flush { node.stop() }
            isFinished = true
            isAudioReady = false
            continuation.yield(.finished(token: current.token))

        case .retired(let generation, let token):
            guard generation == self.generation else { return }
            if let deck = retiring.removeValue(forKey: token) {
                deck.cancel()
            } else if token == current?.token {
                exhausted.insert(token)
            }

        case .failed(let token, let failure, let wasInStream):
            if token == current?.token {
                generation = feeder.flush { node.stop() }
                discardDecks()
                feeder.configure { $0?.reset(main: nil) }
                isAudioReady = false
                continuation.yield(.failed(token: token, failure))
            } else if token == next?.token {
                next?.cancel()
                next = nil
                if wasInStream, let current { rebuild(current, at: position()) }
                continuation.yield(.failed(token: token, failure))
            }
        }
    }

    private func makeDeck(_ item: Item, token: Int, at position: TimeInterval) -> Deck? {
        let source: any AudioByteSource
        do {
            switch item.source {
            case .remote(let request): source = try ProgressiveDownload(request: request, session: session)
            case .file(let url): source = try FileByteSource(url: url)
            case .custom(let custom): source = custom
            }
        } catch {
            report(token, error.localizedDescription)
            return nil
        }
        return Deck(
            token: token, source: source, fileExtension: item.fileExtension, gain: item.gain,
            startPosition: position, wake: { [feeder] in feeder.wake() }
        )
    }

    private func report(_ token: Int, _ message: String) {
        continuation.yield(.failed(token: token, Failure(message: message, isUnsupportedFormat: false)))
    }

    private func startNode() {
        #if os(iOS)
        // Without an active session the output stays silent on iOS. If the system won't grant it right now
        // (phone call), that is not an error of the song: it stays loaded and paused.
        do {
            try PlaybackSession.activate()
        } catch {
            wantsToPlay = false
            continuation.yield(.changed)
            return
        }
        #endif
        do {
            if !engine.isRunning { try engine.start() }
            if !node.isPlaying { try node.playAudio() }
        } catch {
            guard let token = current?.token else { return }
            generation = feeder.flush { node.stop() }
            discardDecks()
            feeder.configure { $0?.reset(main: nil) }
            isAudioReady = false
            report(token, String(localized: "The audio output can’t be started.", bundle: .module))
        }
    }

    /// Discards what the node has queued and rebuilds the stream with `deck` at `position`.
    /// The announced successor stays and starts over from the beginning.
    private func rebuild(_ deck: Deck, at position: TimeInterval, reconnecting: Bool = false) {
        generation = feeder.flush { node.stop() }
        isAudioReady = false
        isFinished = false
        for retired in retiring.values { retired.cancel() }
        retiring = [:]
        exhausted = []
        if reconnecting {
            streamFormat = nil
            guard prepareGraph() else {
                let token = deck.token
                discardDecks()
                feeder.configure { $0?.reset(main: nil) }
                report(token, String(localized: "The audio output doesn’t accept this format.", bundle: .module))
                return
            }
        }
        let following = next.map { (deck: $0, transition: nextTransition) }
        feeder.configure { mixdown in
            deck.seek(to: position)
            following?.deck.seek(to: 0)
            mixdown?.reset(main: deck, next: following)
        }
        lastPosition = position
        feeder.endFlush()
    }

    private func discardDecks(keeping kept: Deck? = nil) {
        for deck in [current, next] + Array(retiring.values) where deck !== kept {
            deck?.cancel()
        }
        current = nil
        next = nil
        retiring = [:]
        exhausted = []
    }

    /// Connects the player node, equalizer and output in the format of the audio stream: stereo in the
    /// output device's sample rate. Only call while the feeder is on hold.
    private func prepareGraph() -> Bool {
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate > 0 ? rate : 44_100, channels: 2) else {
            return false
        }
        if let streamFormat, streamFormat == format { return true }
        equalizerUnit.removeTap(onBus: 0)
        engine.disconnectNodeOutput(node)
        engine.disconnectNodeOutput(equalizerUnit)
        engine.disconnectNodeOutput(limiter)
        do {
            try engine.connectNode(node, to: equalizerUnit, format: format)
            try engine.connectNode(equalizerUnit, to: limiter, format: format)
            try engine.connectNode(limiter, to: engine.mainMixerNode, format: format)
        } catch {
            streamFormat = nil
            return false
        }
        streamFormat = format
        engine.mainMixerNode.outputVolume = volume
        equalizer.apply(to: equalizerUnit)
        installMeterTap()
        feeder.configure { $0 = Mixdown(format: format) }
        return true
    }

    private func position() -> TimeInterval {
        guard isAudioReady, let current, let time = playerSampleTime(),
              let audible = feeder.audible(atSampleTime: time), audible.token == current.token else {
            return lastPosition
        }
        lastPosition = audible.position
        return lastPosition
    }

    /// The node's clock: frames since it was last started from scratch, pauses not counted.
    private func playerSampleTime() -> Int64? {
        guard node.isPlaying, let renderTime = node.lastRenderTime, renderTime.isSampleTimeValid,
              let time = node.playerTime(forNodeTime: renderTime) else { return nil }
        return time.sampleTime
    }

    // MARK: - Output device

    private func observeConfigurationChanges() {
        guard configurationObserver == nil else { return }
        let token = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            Task { await self?.configurationChanged() }
        }
        configurationObserver = ObserverToken(token)
    }

    /// Different output device (headphones plugged in, device switched): the engine has stopped and dropped
    /// its connections. Reconnect and continue playing at the same position.
    private func configurationChanged() {
        guard let current, !isFinished else {
            streamFormat = nil
            return
        }
        // The engine has already stopped, so the node's clock may no longer answer and `lastPosition` is only
        // as fresh as the last query. The end of the last buffer played is a lower bound that is never stale.
        var resumeAt = position()
        if let heard = feeder.lastPlayed(), heard.token == current.token {
            resumeAt = max(resumeAt, heard.position)
        }
        rebuild(current, at: resumeAt, reconnecting: true)
        continuation.yield(.changed)
    }

    private func installMeterTap() {
        equalizerUnit.removeTap(onBus: 0)
        guard let meter, let format = streamFormat else { return }
        // The level is only for checking; playback works the same without it.
        try? equalizerUnit.installAudioTap(onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate / 5), format: nil) { buffer, _ in
            meter.record(buffer)
        }
    }
}

/// Keeps the notification observer so that it can be removed when the player goes away.
private final class ObserverToken: @unchecked Sendable {
    let token: any NSObjectProtocol

    init(_ token: any NSObjectProtocol) {
        self.token = token
    }
}

// MARK: - Level

private final class Meter: Sendable {
    private let peak = Mutex<Float>(0)

    func record(_ buffer: AVReadOnlyAudioPCMBuffer) {
        guard case .float(let samples) = buffer.channelData(0) else { return }
        var highest: Float = 0
        for index in samples.indices {
            highest = max(highest, abs(samples[index]))
        }
        peak.withLock { $0 = max($0, highest) }
    }

    func take() -> Float {
        peak.withLock { value in
            let taken = value
            value = 0
            return taken
        }
    }
}

// MARK: - Feeder

/// Fetches the audio stream piece by piece from the mixer and hands it to the player node, always about
/// one and a half seconds ahead. Keeps track of which song plays at which point of the stream, and decides
/// with a `StartGate` when the node may (re)start.
private final class Feeder: @unchecked Sendable {
    enum Signal: Sendable {
        /// The node has audio queued (again).
        case ready(Int)
        case starved(Int)
        /// Everything played, nothing follows.
        case ended(Int)
        /// The announced song can be heard now.
        case advanced(Int, token: Int)
        /// The mixer no longer needs this song.
        case retired(Int, token: Int)
        case failed(token: Int, AudioPlayer.Failure, wasInStream: Bool)
    }

    let signals: AsyncStream<Signal>
    private let continuation: AsyncStream<Signal>.Continuation
    private let node: AVAudioPlayerNode

    /// This many buffers of at most a quarter second each are queued at the node.
    private static let queueLimit = 6

    /// Guards handing buffers to the node: whoever holds it can be sure the thread isn't handing anything
    /// over right now. The node's callbacks never need it, so `node.stop()` can run under it without the
    /// two blocking each other.
    private let handover = NSLock()
    private let mixLock = NSLock()
    /// Only under `mixLock`.
    private var mixdown: Mixdown?

    private let condition = NSCondition()
    // Everything below only under `condition`.
    private var isCancelled = false
    private var isStarted = false
    /// The player is rebuilding; meanwhile nothing is fetched and nothing handed over.
    private var isHolding = true
    /// The mixer had nothing left last time; continue only once something happens.
    private var isIdle = false
    private var hasNews = false
    private var generation = 0
    private var queued = 0
    private var isAnnounced = false
    private var hasEnded = false
    private var didReportEnd = false
    private var sampleRate: Double = 44_100
    private var scheduledFrames: Int64 = 0
    private var playedFrames: Int64 = 0
    /// From which frame of the stream which song plays, and at which position it is there.
    private var timeline: [(frame: Int64, token: Int, position: TimeInterval)] = []
    private var announced = 1
    private var gate = StartGate()
    /// The node ran dry; nothing is handed over until the player has paused it (`resumeAfterUnderrun`).
    private var isAwaitingPause = false
    /// The node's clock minus this is the frame of the stream: the silence the node counted while it had
    /// run dry is left out.
    private var sampleOffset: Int64 = 0

    init(node: AVAudioPlayerNode) {
        self.node = node
        (signals, continuation) = AsyncStream.makeStream(bufferingPolicy: .unbounded)
    }

    // MARK: Called by the player

    func start() {
        condition.lock()
        let shouldStart = !isStarted && !isCancelled
        isStarted = true
        condition.unlock()
        guard shouldStart else { return }
        let thread = Thread { [self] in run() }
        thread.name = "NaviTunes Mixdown"
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    /// First step of every rebuild: from now on nothing is handed over, and `stop` empties the node.
    /// `configure` and `endFlush` follow. Returns the new generation.
    func flush(stopping stop: () -> Void) -> Int {
        handover.lock()
        defer { handover.unlock() }
        condition.lock()
        generation += 1
        isHolding = true
        queued = 0
        isAnnounced = false
        hasEnded = false
        didReportEnd = false
        scheduledFrames = 0
        playedFrames = 0
        timeline = []
        announced = 1
        gate = StartGate()
        isAwaitingPause = false
        sampleOffset = 0
        let generation = generation
        condition.unlock()
        stop()
        return generation
    }

    /// Accesses the mixer while the thread isn't rendering.
    func configure(_ body: (inout Mixdown?) -> Void) {
        mixLock.lock()
        body(&mixdown)
        let rate = mixdown?.format.sampleRate
        mixLock.unlock()
        if let rate {
            condition.withLock { sampleRate = rate }
        }
    }

    func endFlush() {
        condition.lock()
        isHolding = false
        isIdle = false
        hasNews = true
        condition.broadcast()
        condition.unlock()
    }

    /// There is something new (a deck has decoded, a successor was announced).
    func wake() {
        condition.lock()
        hasNews = true
        condition.broadcast()
        condition.unlock()
    }

    func cancel() {
        handover.lock()
        condition.lock()
        isCancelled = true
        condition.broadcast()
        condition.unlock()
        handover.unlock()
        continuation.finish()
    }

    /// The player has paused the node after it ran dry (`starved`). `sampleTime` is the node's clock read
    /// just before; nothing was handed over since it ran dry, so everything past `playedFrames` was silence.
    func resumeAfterUnderrun(_ generation: Int, sampleTime: Int64?) {
        condition.lock()
        defer { condition.unlock() }
        guard generation == self.generation else { return }
        if let sampleTime, sampleTime - sampleOffset > playedFrames {
            sampleOffset = sampleTime - playedFrames
        }
        isAwaitingPause = false
        hasNews = true
        condition.broadcast()
    }

    /// Which song plays at this time of the node's clock, and at which position (seconds). Never beyond what
    /// has been handed over.
    func audible(atSampleTime sampleTime: Int64) -> (token: Int, position: TimeInterval)? {
        condition.lock()
        defer { condition.unlock() }
        return entry(atFrame: min(max(0, sampleTime - sampleOffset), scheduledFrames))
    }

    /// Song and position at the end of the last buffer played completely. Behind the audible position by at
    /// most one buffer, but it never depends on the node's clock.
    func lastPlayed() -> (token: Int, position: TimeInterval)? {
        condition.lock()
        defer { condition.unlock() }
        return entry(atFrame: playedFrames)
    }

    /// Under `condition`.
    private func entry(atFrame frame: Int64) -> (token: Int, position: TimeInterval)? {
        guard let entry = timeline.last(where: { $0.frame <= frame }) ?? timeline.first else { return nil }
        return (entry.token, entry.position + Double(max(0, frame - entry.frame)) / sampleRate)
    }

    // MARK: Thread

    private func run() {
        while true {
            condition.lock()
            // With a full queue there is nothing to fetch; while rebuffering, though, news from the decks may
            // be enough to start again.
            while !isCancelled,
                  isHolding || isAwaitingPause || (queued >= Self.queueLimit && !(gate.isRebuffering && hasNews))
                  || (isIdle && !hasNews) {
                condition.wait()
            }
            if isCancelled {
                condition.unlock()
                return
            }
            hasNews = false
            let generation = generation
            let frames = Int(max(1_024, sampleRate / 4))
            let canRender = queued < Self.queueLimit
            condition.unlock()

            // If a rebuild happened in the meantime, this round must not take anything from the decks.
            mixLock.lock()
            let isStale = condition.withLock { generation != self.generation || isHolding }
            let output = isStale || !canRender ? nil : mixdown?.render(frames: frames)
            let ahead = isStale ? nil : mixdown?.bufferedAhead()
            let hasMixdown = mixdown != nil
            mixLock.unlock()
            if isStale { continue }

            handover.lock()
            condition.lock()
            if isCancelled {
                condition.unlock()
                handover.unlock()
                return
            }
            // A rebuild happened in the meantime: this piece belongs to the old state.
            guard generation == self.generation, !isHolding else {
                condition.unlock()
                handover.unlock()
                continue
            }
            guard let output else {
                if !hasMixdown { isIdle = true }
                announceReadyIfAllowed(generation, ahead: ahead)
                condition.unlock()
                handover.unlock()
                continue
            }

            for failure in output.failures {
                continuation.yield(.failed(token: failure.token, failure.failure, wasInStream: failure.wasInStream))
            }
            for token in output.retired {
                continuation.yield(.retired(generation, token: token))
            }
            let base = scheduledFrames
            for mark in output.marks {
                timeline.append((base + Int64(mark.frame), mark.token, mark.position))
            }
            // A buffer ends at every song change so that its callback reports the change on time.
            var pieces: [(buffer: AVAudioPCMBuffer, end: Int64)] = []
            if let buffer = output.buffer {
                let length = Int(buffer.frameLength)
                let cuts = Set(output.marks.map(\.frame)).filter { $0 > 0 && $0 < length }.sorted() + [length]
                var start = 0
                for cut in cuts {
                    if let piece = start == 0 && cut == length ? buffer : Self.slice(buffer, from: start, count: cut - start) {
                        pieces.append((piece, base + Int64(cut)))
                    }
                    start = cut
                }
                scheduledFrames += Int64(length)
                queued += pieces.count
            }
            switch output.state {
            case .more:
                isIdle = false
            case .starved:
                isIdle = true
            case .ended:
                isIdle = true
                hasEnded = true
            }
            if pieces.isEmpty {
                announceAdvances(generation)
                reportEndIfDone(generation)
            }
            condition.unlock()

            for piece in pieces {
                node.scheduleBuffer(piece.buffer, completionCallbackType: .dataPlayedBack, completionHandler: { [weak self] in
                    self?.bufferPlayed(generation, upTo: piece.end)
                })
            }

            condition.lock()
            announceReadyIfAllowed(generation, ahead: ahead)
            condition.unlock()
            handover.unlock()
        }
    }

    /// Tells the player the node may play, once the gate allows it. Under `condition`.
    private func announceReadyIfAllowed(_ generation: Int, ahead: (seconds: TimeInterval, isComplete: Bool)?) {
        // While the node ran dry and isn't paused yet, a start would be undone at once.
        guard !isAnnounced, !isAwaitingPause, generation == self.generation, !isHolding else { return }
        let queuedSeconds = Double(max(0, scheduledFrames - playedFrames)) / sampleRate
        let isComplete = hasEnded || (ahead?.isComplete ?? true)
        guard gate.allowsStart(queued: queuedSeconds, ahead: ahead?.seconds ?? 0, isComplete: isComplete) else { return }
        isAnnounced = true
        continuation.yield(.ready(generation))
    }

    private func bufferPlayed(_ generation: Int, upTo frame: Int64) {
        condition.lock()
        defer { condition.unlock() }
        guard !isCancelled, generation == self.generation, !isHolding else { return }
        queued -= 1
        playedFrames = max(playedFrames, frame)
        announceAdvances(generation)
        if queued == 0 {
            if hasEnded {
                reportEndIfDone(generation)
            } else {
                // A round already underway may still hand over its piece; the node then plays it before the
                // player pauses it, and the position lags by that much at most.
                isAnnounced = false
                isAwaitingPause = true
                gate.ranDry()
                continuation.yield(.starved(generation))
            }
        }
        condition.broadcast()
    }

    /// Reports every song change whose point in the stream has been played by now. Under `condition`.
    private func announceAdvances(_ generation: Int) {
        while announced < timeline.count, timeline[announced].frame <= playedFrames {
            continuation.yield(.advanced(generation, token: timeline[announced].token))
            announced += 1
        }
    }

    /// Under `condition`.
    private func reportEndIfDone(_ generation: Int) {
        guard hasEnded, queued == 0, !didReportEnd else { return }
        didReportEnd = true
        continuation.yield(.ended(generation))
    }

    private static func slice(_ buffer: AVAudioPCMBuffer, from start: Int, count: Int) -> AVAudioPCMBuffer? {
        guard count > 0, let piece = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: AVAudioFrameCount(count)),
              let source = buffer.floatChannelData, let target = piece.floatChannelData else { return nil }
        for channel in 0..<Int(buffer.format.channelCount) {
            target[channel].update(from: source[channel] + start, count: count)
        }
        piece.frameLength = AVAudioFrameCount(count)
        return piece
    }
}
