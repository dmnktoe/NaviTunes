import Accelerate
@preconcurrency import AVFoundation
import Foundation

/// Converts a song's audio into the format of the output stream (sample rate of the output device, stereo).
///
/// When several songs in the same format follow each other gaplessly, they run through the same strand.
/// That way even sample rate conversion stays click-free across the song boundary.
final class Strand {
    enum Input {
        case chunk(AVAudioPCMBuffer)
        /// Nothing available right now, maybe later.
        case none
        case end
    }

    /// Fades the strand in or out.
    struct Envelope {
        enum Kind { case fadeIn, fadeOut }

        var kind: Kind
        /// Output frame of the strand where the fade begins.
        var start: Int64
        var length: Int

        var end: Int64 { start + Int64(length) }

        func gain(at frame: Int64) -> Float {
            let progress = min(max(Double(frame - start) / Double(max(length, 1)), 0), 1)
            // Equal power: the sum of two different songs stays equally loud.
            switch kind {
            case .fadeIn: return Float(sin(progress * .pi / 2))
            case .fadeOut: return Float(cos(progress * .pi / 2))
            }
        }
    }

    let rawFormat: AVAudioFormat
    private let streamFormat: AVAudioFormat
    /// Output frames per input frame.
    let ratio: Double
    private let converter: AVAudioConverter?
    private let intermediate: AVAudioFormat?
    /// The piece delivered last: when copying directly, its remainder; when converting, the converter holds it.
    private var held: AVAudioPCMBuffer?
    private var heldOffset = 0

    /// Input frames picked up so far.
    private(set) var inputFrames: Int64 = 0
    private(set) var outputFrames: Int64 = 0
    /// The input has ended and everything has been output.
    private(set) var isFinished = false
    var envelope: Envelope?

    init?(rawFormat: AVAudioFormat, streamFormat: AVAudioFormat) {
        self.rawFormat = rawFormat
        self.streamFormat = streamFormat
        ratio = streamFormat.sampleRate / rawFormat.sampleRate
        if rawFormat.sampleRate == streamFormat.sampleRate {
            converter = nil
            intermediate = nil
        } else {
            // The converter only converts the sample rate; mono is turned into stereo by hand afterwards.
            guard let intermediate = AVAudioFormat(
                standardFormatWithSampleRate: streamFormat.sampleRate, channels: rawFormat.channelCount
            ), let converter = AVAudioConverter(from: rawFormat, to: intermediate) else { return nil }
            converter.sampleRateConverterQuality = AVAudioQuality.max.rawValue
            self.converter = converter
            self.intermediate = intermediate
        }
    }

    func accepts(_ format: AVAudioFormat) -> Bool {
        format.sampleRate == rawFormat.sampleRate && format.channelCount == rawFormat.channelCount
    }

    /// Output frame at which the next input frame not yet picked up will be heard.
    var outputIndexOfNextInput: Int64 {
        Int64((Double(inputFrames) * ratio).rounded())
    }

    /// How many frames are still to come if the source holds `rawBuffered` more frames and then ends.
    func remainingOutput(rawBuffered: Int) -> Int {
        if converter == nil {
            return rawBuffered + (held.map { Int($0.frameLength) - heldOffset } ?? 0)
        }
        return max(0, Int(Int64((Double(inputFrames + Int64(rawBuffered)) * ratio).rounded()) - outputFrames))
    }

    /// Writes up to `frames` frames to `out` from `offset`. Returns how many were written.
    func produce(into out: AVAudioPCMBuffer, at offset: Int, frames: Int, input: () -> Input) -> Int {
        guard frames > 0, !isFinished else { return 0 }
        let written = converter == nil
            ? copy(into: out, at: offset, frames: frames, input: input)
            : convert(into: out, at: offset, frames: frames, input: input)
        if let envelope, written > 0 { apply(envelope, to: out, at: offset, frames: written) }
        outputFrames += Int64(written)
        return written
    }

    private func copy(into out: AVAudioPCMBuffer, at offset: Int, frames: Int, input: () -> Input) -> Int {
        var written = 0
        while written < frames {
            if held == nil {
                switch input() {
                case .chunk(let chunk):
                    held = chunk
                    heldOffset = 0
                    inputFrames += Int64(chunk.frameLength)
                case .none:
                    return written
                case .end:
                    isFinished = true
                    return written
                }
            }
            guard let chunk = held else { break }
            let count = min(frames - written, Int(chunk.frameLength) - heldOffset)
            write(chunk, from: heldOffset, to: out, at: offset + written, frames: count)
            written += count
            heldOffset += count
            if heldOffset >= Int(chunk.frameLength) { held = nil }
        }
        return written
    }

    private func convert(into out: AVAudioPCMBuffer, at offset: Int, frames: Int, input: () -> Input) -> Int {
        guard let converter, let intermediate,
              let scratch = AVAudioPCMBuffer(pcmFormat: intermediate, frameCapacity: AVAudioFrameCount(frames)) else {
            isFinished = true
            return 0
        }
        var error: NSError?
        let status = converter.convert(to: scratch, error: &error) { [self] _, inputStatus in
            switch input() {
            case .chunk(let chunk):
                // The converter reads from the piece until it asks for the next one.
                held = chunk
                inputFrames += Int64(chunk.frameLength)
                inputStatus.pointee = .haveData
                return chunk
            case .none:
                inputStatus.pointee = .noDataNow
                return nil
            case .end:
                inputStatus.pointee = .endOfStream
                return nil
            }
        }
        let written = min(Int(scratch.frameLength), frames)
        if written > 0 { write(scratch, from: 0, to: out, at: offset, frames: written) }
        if status == .endOfStream || status == .error { isFinished = true }
        return written
    }

    /// Copies frames into the stereo output; mono goes to both channels.
    private func write(_ source: AVAudioPCMBuffer, from sourceOffset: Int, to out: AVAudioPCMBuffer, at offset: Int, frames: Int) {
        guard let from = source.floatChannelData, let to = out.floatChannelData else { return }
        let sourceChannels = Int(source.format.channelCount)
        for channel in 0..<Int(out.format.channelCount) {
            let input = from[min(channel, sourceChannels - 1)] + sourceOffset
            (to[channel] + offset).update(from: input, count: frames)
        }
    }

    private func apply(_ envelope: Envelope, to out: AVAudioPCMBuffer, at offset: Int, frames: Int) {
        guard let data = out.floatChannelData else { return }
        var gains = [Float](repeating: 0, count: frames)
        for index in 0..<frames {
            gains[index] = envelope.gain(at: outputFrames + Int64(index))
        }
        for channel in 0..<Int(out.format.channelCount) {
            let samples = data[channel] + offset
            vDSP_vmul(samples, 1, gains, 1, samples, 1, vDSP_Length(frames))
        }
    }
}

/// The mixer: turns the current and the preloaded song into one continuous audio stream.
///
/// It knows the song that is playing, the one currently fading out, and the one that comes next. At the
/// end of a song the next one follows gaplessly or with a crossfade. The mixer never waits: if audio is
/// missing, it delivers less and reports that.
///
/// Not thread-safe; whoever uses it makes sure only one caller accesses it at a time.
final class Mixdown {
    typealias Transition = AudioPlayer.Transition

    /// From this frame of the delivered buffer on, `token` is the current song, at `position`.
    struct Mark: Equatable {
        var frame: Int
        var token: Int
        var position: TimeInterval
    }

    enum State: Equatable {
        case more
        /// Audio is missing (the song is still loading); continue later.
        case starved
        /// Everything played, nothing follows.
        case ended
    }

    struct Output {
        var buffer: AVAudioPCMBuffer?
        var marks: [Mark] = []
        var state: State = .more
        /// `wasInStream`: the song was already part of the delivered stream.
        var failures: [(token: Int, failure: AudioPlayer.Failure, wasInStream: Bool)] = []
        /// Songs the mixer no longer needs anything from.
        var retired: [Int] = []
    }

    private final class Voice {
        var deck: Deck
        var strand: Strand?
        var startPosition: TimeInterval

        init(deck: Deck) {
            self.deck = deck
            startPosition = deck.startPosition
        }
    }

    let format: AVAudioFormat
    private var main: Voice?
    private var fading: Voice?
    private var upNext: (deck: Deck, transition: Transition)?
    /// Gapless transitions already in the strand but not yet output.
    private var pendingMarks: [(frame: Int64, token: Int, position: TimeInterval)] = []
    private var needsMark = false
    private var hasEnded = false
    private var retired: [Int] = []

    init(format: AVAudioFormat) {
        self.format = format
    }

    // MARK: - Setup

    /// Starts over with `deck`, optionally with a successor.
    func reset(main deck: Deck?, next: (deck: Deck, transition: Transition)? = nil) {
        main = deck.map(Voice.init)
        fading = nil
        upNext = next
        pendingMarks = []
        needsMark = deck != nil
        hasEnded = false
        retired = []
    }

    /// Sets what comes after the current song. Only takes effect while the previous successor hasn't
    /// started yet (see `pendingNextToken`).
    func setNext(_ next: (deck: Deck, transition: Transition)?) {
        upNext = next
    }

    /// The successor, as long as it hasn't entered the stream yet.
    var pendingNextToken: Int? { upNext?.deck.token }

    /// How much of the current song is decoded but not delivered yet (seconds), and whether that is all of it.
    /// What the strand still holds (less than one decoded piece) is not counted.
    func bufferedAhead() -> (seconds: TimeInterval, isComplete: Bool) {
        guard let voice = main else { return (0, true) }
        let status = voice.deck.status()
        let isComplete = status.reachedEnd || status.failure != nil
        guard let raw = status.format, raw.sampleRate > 0 else { return (0, isComplete) }
        return (Double(status.bufferedFrames) / raw.sampleRate, isComplete)
    }

    // MARK: - Rendering

    func render(frames requested: Int) -> Output {
        var output = mix(frames: requested)
        output.retired = retired
        retired = []
        return output
    }

    private func mix(frames requested: Int) -> Output {
        var output = Output()

        if let next = upNext, let failure = next.deck.status().failure {
            output.failures.append((next.deck.token, failure, false))
            upNext = nil
        }
        guard var voice = main else {
            output.state = hasEnded ? .ended : .starved
            return output
        }
        if needsMark {
            output.marks.append(Mark(frame: 0, token: voice.deck.token, position: voice.startPosition))
            needsMark = false
        }

        let status = voice.deck.status()
        if let failure = status.failure {
            output.failures.append((voice.deck.token, failure, true))
            main = nil
            fading = nil
            output.state = .starved
            return output
        }
        if voice.strand == nil {
            guard let raw = status.format else {
                output.state = .starved
                return output
            }
            guard let strand = Strand(rawFormat: raw, streamFormat: format) else {
                output.failures.append((voice.deck.token, AudioPlayer.Failure(
                    message: String(localized: "The audio output doesn’t accept this format.", bundle: .module),
                    isUnsupportedFormat: false
                ), true))
                main = nil
                output.state = .starved
                return output
            }
            voice.strand = strand
        }
        guard var strand = voice.strand else { return output }

        // The crossfade begins as soon as only the fade length is left of the current song.
        var wanted = requested
        if fading == nil, let next = upNext, case .crossfade(let seconds) = next.transition, seconds > 0,
           next.deck.status().format != nil, status.reachedEnd {
            let remaining = strand.remainingOutput(rawBuffered: status.bufferedFrames)
            let fadeFrames = Int(seconds * format.sampleRate)
            if remaining <= fadeFrames, remaining > 0 {
                strand.envelope = Strand.Envelope(kind: .fadeOut, start: strand.outputFrames, length: remaining)
                fading = voice
                let incoming = Voice(deck: next.deck)
                if let raw = next.deck.status().format, let fresh = Strand(rawFormat: raw, streamFormat: format) {
                    fresh.envelope = Strand.Envelope(kind: .fadeIn, start: 0, length: remaining)
                    incoming.strand = fresh
                    strand = fresh
                }
                main = incoming
                upNext = nil
                pendingMarks = []
                output.marks.append(Mark(frame: 0, token: incoming.deck.token, position: incoming.startPosition))
                voice = incoming
                guard incoming.strand != nil else {
                    output.state = .starved
                    return output
                }
            } else if remaining > fadeFrames {
                // Don't deliver past the start of the fade, so that it begins at a buffer boundary.
                wanted = min(wanted, remaining - fadeFrames)
            }
        }

        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(max(wanted, 1))) else {
            output.state = .starved
            return output
        }
        let before = strand.outputFrames
        let own = strand.produce(into: buffer, at: 0, frames: wanted) { self.input(for: voice, isMain: true) }
        var got = own

        // Gapless transitions that are now in the buffer.
        pendingMarks.removeAll { pending in
            guard pending.frame <= strand.outputFrames else { return false }
            let frame = Int(max(0, pending.frame - before))
            output.marks.append(Mark(frame: min(frame, own), token: pending.token, position: pending.position))
            return true
        }

        if let outgoing = fading, let tail = outgoing.strand {
            if own > 0, let scratch = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(own)) {
                let count = tail.produce(into: scratch, at: 0, frames: own) { self.input(for: outgoing, isMain: false) }
                add(scratch, frames: count, to: buffer)
            }
            // The new song was shorter than the fade: the rest of the old one plays out alone.
            if strand.isFinished, own < wanted {
                got += tail.produce(into: buffer, at: own, frames: wanted - own) { self.input(for: outgoing, isMain: false) }
            }
            if tail.isFinished || tail.envelope.map({ tail.outputFrames >= $0.end }) ?? true || (strand.isFinished && got == 0) {
                retired.append(outgoing.deck.token)
                fading = nil
            }
        }

        buffer.frameLength = AVAudioFrameCount(got)
        if got > 0 { output.buffer = buffer }

        if strand.isFinished, fading != nil {
            output.state = .more
        } else if strand.isFinished {
            // The current song has ended and the next one couldn't follow seamlessly.
            retired.append(voice.deck.token)
            if let next = upNext {
                let following = Voice(deck: next.deck)
                main = following
                upNext = nil
                output.marks.append(Mark(frame: got, token: following.deck.token, position: following.startPosition))
                output.state = .more
            } else {
                main = nil
                hasEnded = true
                output.state = .ended
            }
        } else {
            output.state = got > 0 ? .more : .starved
        }
        return output
    }

    private func input(for voice: Voice, isMain: Bool) -> Strand.Input {
        if let chunk = voice.deck.pop() {
            scale(chunk, by: voice.deck.gain)
            return .chunk(chunk)
        }
        let status = voice.deck.status()
        guard status.failure == nil, status.reachedEnd, status.bufferedFrames == 0 else { return .none }

        // The song is used up. If the next one fits, it follows gaplessly in the same strand.
        if isMain, let strand = voice.strand, let next = upNext, next.transition == .gapless,
           let raw = next.deck.status().format, strand.accepts(raw) {
            retired.append(voice.deck.token)
            pendingMarks.append((strand.outputIndexOfNextInput, next.deck.token, next.deck.startPosition))
            voice.deck = next.deck
            voice.startPosition = next.deck.startPosition
            upNext = nil
            if let chunk = voice.deck.pop() {
                scale(chunk, by: voice.deck.gain)
                return .chunk(chunk)
            }
            return .none
        }
        return .end
    }

    private func scale(_ chunk: AVAudioPCMBuffer, by gain: Float) {
        guard gain != 1, let data = chunk.floatChannelData else { return }
        var factor = gain
        for channel in 0..<Int(chunk.format.channelCount) {
            vDSP_vsmul(data[channel], 1, &factor, data[channel], 1, vDSP_Length(chunk.frameLength))
        }
    }

    private func add(_ source: AVAudioPCMBuffer, frames: Int, to target: AVAudioPCMBuffer) {
        guard frames > 0, let from = source.floatChannelData, let to = target.floatChannelData else { return }
        for channel in 0..<Int(target.format.channelCount) {
            vDSP_vadd(from[channel], 1, to[channel], 1, to[channel], 1, vDSP_Length(frames))
        }
    }
}
