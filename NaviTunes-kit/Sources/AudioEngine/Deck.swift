@preconcurrency import AVFoundation
import Foundation

/// A loaded song: source, decoder and a thread that always decodes a few seconds ahead.
///
/// The buffer is kept in the file's format; the mixer (`Mixdown`) picks it up piece by piece. Because
/// decoding here may wait for the download, the mixer itself never has to wait.
final class Deck: @unchecked Sendable {
    struct Status {
        /// Format of the file; `nil` while it is not open yet.
        var format: AVAudioFormat?
        var bufferedFrames: Int
        /// The decoder is at the end of the file: everything still to come is in the buffer.
        var reachedEnd: Bool
        var failure: AudioPlayer.Failure?
    }

    let token: Int
    let source: any AudioByteSource
    private let fileExtension: String
    /// The thread decodes at most this many seconds ahead.
    private let lookahead: TimeInterval
    private let wake: @Sendable () -> Void

    private let condition = NSCondition()
    // Everything below only under `condition`.
    private var chunks: [AVAudioPCMBuffer] = []
    private var bufferedFrames = 0
    private var format: AVAudioFormat?
    private var reachedEnd = false
    private var failure: AudioPlayer.Failure?
    private var isCancelled = false
    private var isStarted = false
    private var pendingSeek: TimeInterval?
    private var generation = 0
    private var currentGain: Float
    private var position: TimeInterval

    /// - Parameters:
    ///   - gain: Gain as a factor (1 = unchanged), for example from ReplayGain.
    ///   - wake: Called as soon as there is something new for the mixer. Never under one of the deck's locks.
    init(
        token: Int, source: any AudioByteSource, fileExtension: String, gain: Float = 1,
        startPosition: TimeInterval = 0, lookahead: TimeInterval = 15, wake: @escaping @Sendable () -> Void
    ) {
        self.token = token
        self.source = source
        self.fileExtension = fileExtension
        self.lookahead = lookahead
        self.wake = wake
        currentGain = gain
        position = max(0, startPosition)
        pendingSeek = startPosition > 0 ? startPosition : nil
    }

    // MARK: - From outside

    /// Position in the song (seconds) where the buffer begins, or began after the last seek.
    var startPosition: TimeInterval {
        condition.withLock { position }
    }

    var gain: Float {
        get { condition.withLock { currentGain } }
        set { condition.withLock { currentGain = newValue } }
    }

    func start() {
        condition.lock()
        let shouldStart = !isStarted && !isCancelled
        isStarted = true
        condition.unlock()
        guard shouldStart else { return }
        let thread = Thread { [self] in run() }
        thread.name = "NaviTunes Decoder"
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    /// Discards the buffer and decodes again from `seconds`.
    func seek(to seconds: TimeInterval) {
        condition.lock()
        generation += 1
        chunks.removeAll()
        bufferedFrames = 0
        reachedEnd = false
        position = max(0, seconds)
        pendingSeek = position
        condition.broadcast()
        condition.unlock()
        // The thread may be waiting for bytes of the old position that are far from arriving.
        source.interrupt()
    }

    func cancel() {
        condition.lock()
        isCancelled = true
        chunks.removeAll()
        bufferedFrames = 0
        condition.broadcast()
        condition.unlock()
        source.cancel()
    }

    func status() -> Status {
        condition.withLock {
            Status(format: format, bufferedFrames: bufferedFrames, reachedEnd: reachedEnd, failure: failure)
        }
    }

    /// The next piece from the buffer; `nil` if there is none right now.
    func pop() -> AVAudioPCMBuffer? {
        condition.lock()
        defer { condition.unlock() }
        guard !chunks.isEmpty else { return nil }
        let chunk = chunks.removeFirst()
        bufferedFrames -= Int(chunk.frameLength)
        condition.broadcast()
        return chunk
    }

    // MARK: - Decoding thread

    private func run() {
        guard let decoder = open() else { return }
        let format = decoder.format
        let chunkFrames = AVAudioFrameCount(max(1_024, format.sampleRate / 4))
        let limit = Int(lookahead * format.sampleRate)

        condition.lock()
        self.format = format
        condition.unlock()
        wake()

        /// The frame the decoder delivers next.
        var nextFrame: Int64 = 0
        /// A read was interrupted: continue from this frame.
        var resumeFrame: Int64?
        while true {
            condition.lock()
            while !isCancelled, pendingSeek == nil, reachedEnd || bufferedFrames >= limit {
                condition.wait()
            }
            if isCancelled {
                condition.unlock()
                return
            }
            let seek = pendingSeek
            pendingSeek = nil
            let generation = generation
            condition.unlock()

            let target = seek.map { Int64($0 * format.sampleRate) } ?? resumeFrame
            resumeFrame = nil
            var buffer: AVAudioPCMBuffer?
            do {
                if let target {
                    try decoder.seek(toFrame: target)
                    nextFrame = max(0, target)
                }
                buffer = try decoder.read(frames: chunkFrames)
            } catch AudioDecoderError.source(.interrupted) {
                // A seek woke the read, or a wake-up was left over from one: in both cases the decoder's
                // position is uncertain, so it starts again from a known frame. A new seek takes precedence.
                resumeFrame = target ?? nextFrame
                continue
            } catch AudioDecoderError.decoding where target != nil {
                // Seeked past the end: the song is over.
                buffer = nil
            } catch {
                fail(error)
                return
            }
            if let buffer { nextFrame += Int64(buffer.frameLength) }

            condition.lock()
            if isCancelled {
                condition.unlock()
                return
            }
            // A seek happened in the meantime: this piece belongs to the old position.
            if generation != self.generation {
                condition.unlock()
                continue
            }
            if let buffer {
                chunks.append(buffer)
                bufferedFrames += Int(buffer.frameLength)
            } else {
                reachedEnd = true
            }
            condition.unlock()
            wake()
        }
    }

    /// Opens the decoder. `nil` if that failed or the deck was canceled meanwhile.
    private func open() -> AudioDecoder? {
        while true {
            do {
                return try AudioDecoder(source: source, fileExtension: fileExtension)
            } catch AudioDecoderError.source(.interrupted) {
                // A seek during opening; the position is applied once the file is open.
                if condition.withLock({ isCancelled }) { return nil }
            } catch {
                fail(error)
                return nil
            }
        }
    }

    private func fail(_ error: any Error) {
        condition.lock()
        let wasCancelled = isCancelled
        if !wasCancelled {
            var isUnsupported = false
            if case .unsupportedFormat = error as? AudioDecoderError { isUnsupported = true }
            failure = AudioPlayer.Failure(message: error.localizedDescription, isUnsupportedFormat: isUnsupported)
        }
        condition.unlock()
        if !wasCancelled { wake() }
    }
}
