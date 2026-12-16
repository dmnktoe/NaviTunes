@preconcurrency import AVFoundation
import Foundation

/// Ein geladener Titel: Quelle, Decoder und ein Thread, der immer einige Sekunden im Voraus dekodiert.
///
/// Der Vorrat liegt im Format der Datei bereit; das Mischpult (`Mixdown`) holt ihn sich häppchenweise ab.
/// Weil das Dekodieren hier auf den Download warten darf, muss das Mischpult selbst nie warten.
final class Deck: @unchecked Sendable {
    struct Status {
        /// Format der Datei; `nil`, solange sie noch nicht geöffnet ist.
        var format: AVAudioFormat?
        var bufferedFrames: Int
        /// Der Decoder ist am Ende der Datei: Was noch kommt, liegt vollständig im Vorrat.
        var reachedEnd: Bool
        var failure: AudioPlayer.Failure?
    }

    let token: Int
    let source: any AudioByteSource
    private let fileExtension: String
    /// So viele Sekunden dekodiert der Thread höchstens voraus.
    private let lookahead: TimeInterval
    private let wake: @Sendable () -> Void

    private let condition = NSCondition()
    // Alles Folgende nur unter `condition`.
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
    ///   - gain: Verstärkung als Faktor (1 = unverändert), etwa aus ReplayGain.
    ///   - wake: Wird gerufen, sobald es für das Mischpult etwas Neues gibt. Nie unter einer Sperre des Decks.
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

    // MARK: - Von außen

    /// Stelle im Titel (Sekunden), an der der Vorrat beginnt oder nach dem letzten Spulen begann.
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

    /// Verwirft den Vorrat und dekodiert ab `seconds` neu.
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

    /// Das nächste Stück aus dem Vorrat; `nil`, wenn gerade keines da ist.
    func pop() -> AVAudioPCMBuffer? {
        condition.lock()
        defer { condition.unlock() }
        guard !chunks.isEmpty else { return nil }
        let chunk = chunks.removeFirst()
        bufferedFrames -= Int(chunk.frameLength)
        condition.broadcast()
        return chunk
    }

    // MARK: - Dekodier-Thread

    private func run() {
        let decoder: AudioDecoder
        do {
            decoder = try AudioDecoder(source: source, fileExtension: fileExtension)
        } catch {
            fail(error)
            return
        }
        let format = decoder.format
        let chunkFrames = AVAudioFrameCount(max(1_024, format.sampleRate / 4))
        let limit = Int(lookahead * format.sampleRate)

        condition.lock()
        self.format = format
        condition.unlock()
        wake()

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

            var buffer: AVAudioPCMBuffer?
            do {
                if let seek { try decoder.seek(toFrame: Int64(seek * format.sampleRate)) }
                buffer = try decoder.read(frames: chunkFrames)
            } catch AudioDecoderError.decoding where seek != nil {
                // Hinter das Ende gespult: Der Titel ist vorbei.
                buffer = nil
            } catch {
                fail(error)
                return
            }

            condition.lock()
            if isCancelled {
                condition.unlock()
                return
            }
            // Inzwischen wurde gespult: Dieses Stück gehört zur alten Stelle.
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
