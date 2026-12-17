@preconcurrency import AVFoundation
import Foundation

final class Feeder: @unchecked Sendable {
    enum Signal: Sendable {
        case ready(Int)
        case starved(Int)
        case ended(Int)
        case advanced(Int, token: Int)
        case retired(Int, token: Int)
        case failed(token: Int, AudioPlayer.Failure, wasInStream: Bool)
    }

    let signals: AsyncStream<Signal>
    private let continuation: AsyncStream<Signal>.Continuation
    private let node: AVAudioPlayerNode

    private static let queueLimit = 6

    private let handover = NSLock()
    private let mixLock = NSLock()
    private var mixdown: Mixdown?

    private let condition = NSCondition()
    private var isCancelled = false
    private var isStarted = false
    private var isHolding = true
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
    private var timeline: [(frame: Int64, token: Int, position: TimeInterval)] = []
    private var announced = 1
    private var gate = StartGate()
    private var isAwaitingPause = false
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
        thread.name = "yl33ly Music Mixdown"
        thread.qualityOfService = .userInitiated
        thread.start()
    }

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

    func audible(atSampleTime sampleTime: Int64) -> (token: Int, position: TimeInterval)? {
        condition.lock()
        defer { condition.unlock() }
        return entry(atFrame: min(max(0, sampleTime - sampleOffset), scheduledFrames))
    }

    func lastPlayed() -> (token: Int, position: TimeInterval)? {
        condition.lock()
        defer { condition.unlock() }
        return entry(atFrame: playedFrames)
    }

    private func entry(atFrame frame: Int64) -> (token: Int, position: TimeInterval)? {
        guard let entry = timeline.last(where: { $0.frame <= frame }) ?? timeline.first else { return nil }
        return (entry.token, entry.position + Double(max(0, frame - entry.frame)) / sampleRate)
    }

    // MARK: Thread

    private func run() {
        while true {
            condition.lock()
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

    private func announceReadyIfAllowed(_ generation: Int, ahead: (seconds: TimeInterval, isComplete: Bool)?) {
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
                isAnnounced = false
                isAwaitingPause = true
                gate.ranDry()
                continuation.yield(.starved(generation))
            }
        }
        condition.broadcast()
    }

    private func announceAdvances(_ generation: Int) {
        while announced < timeline.count, timeline[announced].frame <= playedFrames {
            continuation.yield(.advanced(generation, token: timeline[announced].token))
            announced += 1
        }
    }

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

