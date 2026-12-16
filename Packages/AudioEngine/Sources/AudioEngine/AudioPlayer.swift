@preconcurrency import AVFoundation
import Foundation

/// Spielt Titel über `AVAudioEngine`, lückenlos oder mit Überblenden.
///
/// Der Player kennt den laufenden Titel und, wenn man ihn ihm nennt (`setNext`), den nächsten. Welcher das
/// ist, entscheidet, wer den Player benutzt; der Player meldet über `events`, wenn er zum nächsten
/// übergegangen oder am Ende angekommen ist.
///
/// Zu jedem Titel gehört ein `Deck` (Download, Decoder, Vorrat). Ein Mischpult (`Mixdown`) macht daraus
/// einen durchgehenden Audiostrom in der Abtastrate des Ausgabegeräts, den ein eigener Thread dem
/// Wiedergabeknoten übergibt. Dahinter liegen Equalizer und Lautstärke.
public actor AudioPlayer {
    public enum Source: Sendable {
        /// Vom Server; gespielt wird schon während des Ladens.
        case remote(URLRequest)
        case file(URL)
        case custom(any AudioByteSource)
    }

    public struct Item: Sendable {
        public var source: Source
        /// Dateiendung als Hinweis auf das Format, z. B. `flac`.
        public var fileExtension: String
        /// Verstärkung als Faktor (1 = unverändert), etwa aus `VolumeAdjustment.factor`.
        public var gain: Float

        public init(source: Source, fileExtension: String, gain: Float = 1) {
            self.source = source
            self.fileExtension = fileExtension
            self.gain = gain
        }
    }

    /// Wie der nächste Titel an den laufenden anschließt.
    public enum Transition: Sendable, Equatable {
        /// Ohne Pause und ohne Überlappung.
        case gapless
        /// Der laufende Titel blendet über so viele Sekunden aus, während der nächste einblendet.
        case crossfade(TimeInterval)
    }

    public enum Phase: Sendable, Equatable {
        /// Kein Titel geladen oder der geladene ist zu Ende.
        case idle
        /// Soll spielen, aber es ist noch kein Audio da (Titel lädt, Spulen, Netz zu langsam).
        case loading
        case playing
        case paused
    }

    public struct Snapshot: Sendable, Equatable {
        /// Kennung des laufenden Titels, wie bei `load` oder `setNext` übergeben.
        public var token: Int?
        public var phase: Phase
        /// Sekunden seit Titelanfang.
        public var position: TimeInterval
        /// Anteil des Titels, der schon geladen ist; `nil`, wenn unbekannt.
        public var downloaded: Double?
        /// Höchster Pegel seit der letzten Abfrage (0 bis 1), nur mit `setMetering(true)`.
        public var peak: Float?
    }

    public struct Failure: Sendable, Equatable {
        public var message: String
        /// Das Format ist das Problem; eine vom Server umgewandelte Fassung könnte gehen.
        public var isUnsupportedFormat: Bool
    }

    public enum Event: Sendable, Equatable {
        /// Der Zustand hat sich geändert; `snapshot()` liefert den neuen.
        case changed
        /// Der mit `setNext` angekündigte Titel läuft jetzt.
        case advanced(token: Int)
        /// Der Titel ist zu Ende und es kam keiner nach.
        case finished(token: Int)
        case failed(token: Int, Failure)
    }

    /// Meldungen des Players. Für genau einen Empfänger.
    public nonisolated let events: AsyncStream<Event>

    private let continuation: AsyncStream<Event>.Continuation
    private let session: URLSession
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let equalizerUnit = AVAudioUnitEQ(numberOfBands: Equalizer.frequencies.count)
    private let feeder: Feeder

    private var current: Deck?
    private var next: Deck?
    private var nextTransition: Transition = .gapless
    /// Abgelöste Titel, deren Rest gerade noch ausblendet.
    private var retiring: [Int: Deck] = [:]
    /// Titel, die das Mischpult schon aufgebraucht hat, während ihr Ende noch zu hören ist.
    private var exhausted: Set<Int> = []
    /// Zählt die Neuanfänge (Laden, Spulen); Meldungen von davor zählen nicht mehr.
    private var generation = 0
    private var wantsToPlay = false
    /// Der Knoten hat Audio vorliegen.
    private var isAudioReady = false
    private var isFinished = false
    private var lastPosition: TimeInterval = 0
    /// Format des Audiostroms; `nil`, solange die Knoten nicht verbunden sind.
    private var streamFormat: AVAudioFormat?
    private var volume: Float = 1
    private var equalizer = Equalizer()
    private var meter: Meter?
    private var isObserving = false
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
    }

    deinit {
        feeder.cancel()
    }

    // MARK: - Steuerung

    /// Lädt einen Titel und ersetzt alles Bisherige.
    /// - Parameters:
    ///   - token: Kennung, mit der Meldungen und `snapshot()` diesen Titel benennen. Ist es die des mit
    ///     `setNext` angekündigten Titels, wird dessen schon geladener Stand weiterbenutzt.
    ///   - position: Startposition in Sekunden.
    ///   - playing: `false` lädt den Titel, ohne ihn zu starten.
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
            report(token, "Die Audioausgabe nimmt dieses Format nicht an.")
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
            // Das vorgeladene Deck kann schon angezapft sein: sicher wieder von vorn.
            if reused != nil { deck.seek(to: 0) }
            mixdown?.reset(main: deck)
        }
        feeder.endFlush()
        feeder.start()
        deck.start()
        continuation.yield(.changed)
    }

    /// Kündigt an, was nach dem laufenden Titel kommt; `nil` nimmt die Ankündigung zurück.
    /// Der Titel wird sofort geladen. Sobald er läuft, meldet der Player `.advanced`.
    public func setNext(_ item: Item?, token: Int, transition: Transition = .gapless) {
        guard let current, !isFinished else { return }
        let previous = next
        let deck = item.flatMap { makeDeck($0, token: token, at: 0) }

        // Solange der bisherige Nachfolger noch nicht in den Strom eingegangen ist, genügt der Tausch.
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
            // Der Übergang ist schon gemischt, aber noch nicht zu hören: an der jetzigen Stelle neu ansetzen.
            rebuild(current, at: position())
        }
        deck?.start()
        feeder.wake()
    }

    /// Ändert die Verstärkung eines geladenen Titels. Wirkt nach etwa einer Sekunde.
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
        // Eine laufende Engine hält das Ausgabegerät wach, auch wenn nichts zu hören ist.
        engine.pause()
        continuation.yield(.changed)
    }

    public func resume() {
        guard current != nil, !isFinished else { return }
        wantsToPlay = true
        if isAudioReady { startNode() }
        continuation.yield(.changed)
    }

    /// Springt im laufenden Titel an eine Stelle (Sekunden).
    public func seek(to seconds: TimeInterval) {
        guard let current else { return }
        rebuild(current, at: max(0, seconds))
        continuation.yield(.changed)
    }

    /// Beendet die Wiedergabe und gibt alle Titel frei.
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

    /// Lautstärke von 0 bis 1.
    public func setVolume(_ value: Float) {
        volume = min(max(value, 0), 1)
        engine.mainMixerNode.outputVolume = volume
    }

    public func setEqualizer(_ value: Equalizer) {
        equalizer = value
        equalizer.apply(to: equalizerUnit)
    }

    /// Misst den Pegel hinter dem Equalizer und vor dem Lautstärkeregler. So lässt sich prüfen, ob
    /// wirklich Audio fließt, auch wenn stumm geschaltet ist.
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

    // MARK: - Ablauf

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
            // Der Vorrat ist aufgebraucht, bevor Nachschub da war: anhalten, bis `ready` wiederkommt.
            guard generation == self.generation else { return }
            lastPosition = position()
            isAudioReady = false
            if node.isPlaying { node.pause() }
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
        // Ohne aktive Sitzung bleibt die Ausgabe auf iOS stumm. Gibt das System sie gerade nicht her
        // (Anruf), ist das kein Fehler des Titels: Er bleibt geladen und angehalten.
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
            report(token, "Die Audioausgabe lässt sich nicht starten.")
        }
    }

    /// Verwirft, was der Knoten vorliegen hat, und setzt den Strom mit `deck` an `position` neu auf.
    /// Der angekündigte Nachfolger bleibt und beginnt wieder von vorn.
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
                report(token, "Die Audioausgabe nimmt dieses Format nicht an.")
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

    /// Verbindet Wiedergabeknoten, Equalizer und Ausgang im Format des Audiostroms: Stereo in der
    /// Abtastrate des Ausgabegeräts. Nur aufrufen, während der Zubringer angehalten ist.
    private func prepareGraph() -> Bool {
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate > 0 ? rate : 44_100, channels: 2) else {
            return false
        }
        if let streamFormat, streamFormat == format { return true }
        equalizerUnit.removeTap(onBus: 0)
        engine.disconnectNodeOutput(node)
        engine.disconnectNodeOutput(equalizerUnit)
        do {
            try engine.connectNode(node, to: equalizerUnit, format: format)
            try engine.connectNode(equalizerUnit, to: engine.mainMixerNode, format: format)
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
        guard isAudioReady, node.isPlaying, let current,
              let renderTime = node.lastRenderTime, renderTime.isSampleTimeValid,
              let time = node.playerTime(forNodeTime: renderTime),
              let audible = feeder.audible(atFrame: time.sampleTime), audible.token == current.token else {
            return lastPosition
        }
        lastPosition = audible.position
        return lastPosition
    }

    // MARK: - Ausgabegerät

    private func observeConfigurationChanges() {
        guard !isObserving else { return }
        isObserving = true
        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            Task { await self?.configurationChanged() }
        }
    }

    /// Anderes Ausgabegerät (Kopfhörer eingesteckt, Gerät gewechselt): Die Engine hat angehalten und ihre
    /// Verbindungen verworfen. Neu verbinden und an derselben Stelle weiterspielen.
    private func configurationChanged() {
        guard let current, !isFinished else {
            streamFormat = nil
            return
        }
        rebuild(current, at: lastPosition, reconnecting: true)
        continuation.yield(.changed)
    }

    private func installMeterTap() {
        equalizerUnit.removeTap(onBus: 0)
        guard let meter, let format = streamFormat else { return }
        // Der Pegel dient nur der Kontrolle; ohne ihn läuft die Wiedergabe genauso.
        try? equalizerUnit.installAudioTap(onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate / 5), format: nil) { buffer, _ in
            meter.record(buffer)
        }
    }
}

// MARK: - Pegel

private final class Meter: @unchecked Sendable {
    private let lock = NSLock()
    private var peak: Float = 0

    func record(_ buffer: AVReadOnlyAudioPCMBuffer) {
        guard case .float(let samples) = buffer.channelData(0) else { return }
        var highest: Float = 0
        for index in samples.indices {
            highest = max(highest, abs(samples[index]))
        }
        lock.withLock { peak = max(peak, highest) }
    }

    func take() -> Float {
        lock.withLock {
            defer { peak = 0 }
            return peak
        }
    }
}

// MARK: - Zubringer

/// Holt den Audiostrom häppchenweise vom Mischpult und übergibt ihn dem Wiedergabeknoten, immer rund
/// anderthalb Sekunden im Voraus. Führt Buch darüber, welcher Titel an welcher Stelle des Stroms läuft.
private final class Feeder: @unchecked Sendable {
    enum Signal: Sendable {
        /// Der Knoten hat (wieder) Audio vorliegen.
        case ready(Int)
        case starved(Int)
        /// Alles gespielt, nichts kommt nach.
        case ended(Int)
        /// Der angekündigte Titel ist jetzt zu hören.
        case advanced(Int, token: Int)
        /// Das Mischpult braucht diesen Titel nicht mehr.
        case retired(Int, token: Int)
        case failed(token: Int, AudioPlayer.Failure, wasInStream: Bool)
    }

    let signals: AsyncStream<Signal>
    private let continuation: AsyncStream<Signal>.Continuation
    private let node: AVAudioPlayerNode

    /// So viele Puffer von höchstens einer Viertelsekunde liegen beim Knoten.
    private static let queueLimit = 6

    /// Schützt das Übergeben an den Knoten: Wer es hält, kann sicher sein, dass der Thread gerade nichts
    /// übergibt. Die Rückrufe des Knotens brauchen es nie; so kann `node.stop()` darunter laufen, ohne
    /// dass sich beide gegenseitig blockieren.
    private let handover = NSLock()
    private let mixLock = NSLock()
    /// Nur unter `mixLock`.
    private var mixdown: Mixdown?

    private let condition = NSCondition()
    // Alles Folgende nur unter `condition`.
    private var isCancelled = false
    private var isStarted = false
    /// Der Player baut gerade um; solange wird nichts geholt und nichts übergeben.
    private var isHolding = true
    /// Das Mischpult hatte zuletzt nichts mehr; weiter erst, wenn sich etwas tut.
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
    /// Ab welchem Frame des Stroms welcher Titel läuft, und an welcher Stelle er dort ist.
    private var timeline: [(frame: Int64, token: Int, position: TimeInterval)] = []
    private var announced = 1

    init(node: AVAudioPlayerNode) {
        self.node = node
        (signals, continuation) = AsyncStream.makeStream(bufferingPolicy: .unbounded)
    }

    // MARK: Vom Player aus

    func start() {
        condition.lock()
        let shouldStart = !isStarted && !isCancelled
        isStarted = true
        condition.unlock()
        guard shouldStart else { return }
        let thread = Thread { [self] in run() }
        thread.name = "NaviTunes Mischpult"
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    /// Erster Schritt bei jedem Umbau: Ab jetzt wird nichts mehr übergeben, und `stop` leert den Knoten.
    /// Danach folgen `configure` und `endFlush`. Liefert die neue Generation.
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
        let generation = generation
        condition.unlock()
        stop()
        return generation
    }

    /// Greift auf das Mischpult zu, während der Thread gerade nicht rechnet.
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

    /// Es gibt etwas Neues (ein Deck hat dekodiert, ein Nachfolger wurde angekündigt).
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

    /// Welcher Titel an diesem Frame des Stroms läuft, und an welcher Stelle (Sekunden).
    func audible(atFrame frame: Int64) -> (token: Int, position: TimeInterval)? {
        condition.lock()
        defer { condition.unlock() }
        guard let entry = timeline.last(where: { $0.frame <= frame }) ?? timeline.first else { return nil }
        return (entry.token, entry.position + Double(max(0, frame - entry.frame)) / sampleRate)
    }

    // MARK: Thread

    private func run() {
        while true {
            condition.lock()
            while !isCancelled, isHolding || queued >= Self.queueLimit || (isIdle && !hasNews) {
                condition.wait()
            }
            if isCancelled {
                condition.unlock()
                return
            }
            hasNews = false
            let generation = generation
            let frames = Int(max(1_024, sampleRate / 4))
            condition.unlock()

            // Wurde inzwischen umgebaut, darf diese Runde den Decks nichts mehr wegnehmen.
            mixLock.lock()
            let isStale = condition.withLock { generation != self.generation || isHolding }
            let output = isStale ? nil : mixdown?.render(frames: frames)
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
            // Inzwischen wurde umgebaut: Dieses Stück gehört zum alten Stand.
            guard generation == self.generation, !isHolding, let output else {
                if !hasMixdown { isIdle = true }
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
            // An jedem Titelwechsel endet ein Puffer, damit dessen Rückruf den Wechsel pünktlich meldet.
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
            if !pieces.isEmpty, !isAnnounced, generation == self.generation, !isHolding {
                isAnnounced = true
                continuation.yield(.ready(generation))
            }
            condition.unlock()
            handover.unlock()
        }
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
                isAnnounced = false
                continuation.yield(.starved(generation))
            }
        }
        condition.broadcast()
    }

    /// Meldet jeden Titelwechsel, dessen Stelle im Strom inzwischen gespielt ist. Unter `condition`.
    private func announceAdvances(_ generation: Int) {
        while announced < timeline.count, timeline[announced].frame <= playedFrames {
            continuation.yield(.advanced(generation, token: timeline[announced].token))
            announced += 1
        }
    }

    /// Unter `condition`.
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
