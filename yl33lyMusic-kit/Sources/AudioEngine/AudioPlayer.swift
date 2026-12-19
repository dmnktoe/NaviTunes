import AudioToolbox
@preconcurrency import AVFoundation
import Foundation
import Synchronization

public actor AudioPlayer {
    public enum Source: Sendable {
        case remote(URLRequest)
        case file(URL)
        case custom(any AudioByteSource)
    }

    public struct Item: Sendable {
        public var source: Source
        public var fileExtension: String
        public var gain: Float

        public init(source: Source, fileExtension: String, gain: Float = 1) {
            self.source = source
            self.fileExtension = fileExtension
            self.gain = gain
        }
    }

    public enum Transition: Sendable, Equatable {
        case gapless
        case crossfade(TimeInterval)
    }

    public enum Phase: Sendable, Equatable {
        case idle
        case loading
        case playing
        case paused
    }

    public struct Snapshot: Sendable, Equatable {
        public var token: Int?
        public var phase: Phase
        public var position: TimeInterval
        public var downloaded: Double?
        public var peak: Float?
    }

    public struct Failure: Sendable, Equatable {
        public var message: String
        public var isUnsupportedFormat: Bool
    }

    public enum Event: Sendable, Equatable {
        case changed
        case advanced(token: Int)
        case finished(token: Int)
        case failed(token: Int, Failure)
    }

    public nonisolated let events: AsyncStream<Event>

    private let continuation: AsyncStream<Event>.Continuation
    private let session: URLSession
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let equalizerUnit = AVAudioUnitEQ(numberOfBands: Equalizer.frequencies.count)
    private let limiter = AVAudioUnitEffect(audioComponentDescription: AudioComponentDescription(
        componentType: kAudioUnitType_Effect, componentSubType: kAudioUnitSubType_PeakLimiter,
        componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0
    ))
    private let feeder: Feeder

    private var current: Deck?
    private var next: Deck?
    private var nextTransition: Transition = .gapless
    private var retiring: [Int: Deck] = [:]
    private var exhausted: Set<Int> = []
    private var generation = 0
    private var wantsToPlay = false
    private var isAudioReady = false
    private var isFinished = false
    private var lastPosition: TimeInterval = 0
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

    static func makeStreamingSession(configuration: URLSessionConfiguration) -> URLSession {
        let delegateQueue = OperationQueue()
        delegateQueue.name = "yl33lyMusic.audio.streaming"
        delegateQueue.maxConcurrentOperationCount = 1
        // Playback deck threads wait for these callbacks when opening or reading a stream.
        delegateQueue.qualityOfService = .userInitiated
        return URLSession(configuration: configuration, delegate: nil, delegateQueue: delegateQueue)
    }

    public init(configuration: URLSessionConfiguration = AudioPlayer.defaultConfiguration) {
        session = Self.makeStreamingSession(configuration: configuration)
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
        session.invalidateAndCancel()
        if let configurationObserver {
            NotificationCenter.default.removeObserver(configurationObserver.token)
        }
        continuation.finish()
    }

    // MARK: - Control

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
            if reused != nil { deck.seek(to: 0) }
            mixdown?.reset(main: deck)
        }
        feeder.endFlush()
        feeder.start()
        deck.start()
        continuation.yield(.changed)
    }

    public func setNext(_ item: Item?, token: Int, transition: Transition = .gapless) {
        guard let current, !isFinished else { return }
        let previous = next
        let deck = item.flatMap { makeDeck($0, token: token, at: 0) }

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
            rebuild(current, at: position())
        }
        deck?.start()
        feeder.wake()
    }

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
        engine.pause()
        continuation.yield(.changed)
    }

    public func resume() {
        guard current != nil, !isFinished else { return }
        wantsToPlay = true
        if isAudioReady { startNode() }
        continuation.yield(.changed)
    }

    public func seek(to seconds: TimeInterval) {
        guard let current else { return }
        rebuild(current, at: max(0, seconds))
        continuation.yield(.changed)
    }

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

    public func setVolume(_ value: Float) {
        volume = min(max(value, 0), 1)
        engine.mainMixerNode.outputVolume = volume
    }

    public func setEqualizer(_ value: Equalizer) {
        equalizer = value
        equalizer.apply(to: equalizerUnit)
    }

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

    private func configurationChanged() {
        guard let current, !isFinished else {
            streamFormat = nil
            return
        }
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
        try? equalizerUnit.installAudioTap(onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate / 5), format: nil) { buffer, _ in
            meter.record(buffer)
        }
    }
}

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

