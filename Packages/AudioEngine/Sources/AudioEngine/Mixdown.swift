import Accelerate
@preconcurrency import AVFoundation
import Foundation

/// Bringt das Audio eines Titels ins Format des Ausgabestroms (Abtastrate des Ausgabegeräts, Stereo).
///
/// Folgen mehrere Titel im selben Format lückenlos aufeinander, laufen sie durch denselben Strang.
/// So bleibt auch eine Umrechnung der Abtastrate über die Titelgrenze hinweg ohne Knacken.
final class Strand {
    enum Input {
        case chunk(AVAudioPCMBuffer)
        /// Gerade nichts da, später vielleicht.
        case none
        case end
    }

    /// Blendet den Strang ein oder aus.
    struct Envelope {
        enum Kind { case fadeIn, fadeOut }

        var kind: Kind
        /// Ausgabe-Frame des Strangs, an dem die Blende beginnt.
        var start: Int64
        var length: Int

        var end: Int64 { start + Int64(length) }

        func gain(at frame: Int64) -> Float {
            let progress = min(max(Double(frame - start) / Double(max(length, 1)), 0), 1)
            // Gleiche Leistung: Die Summe zweier verschiedener Titel bleibt gleich laut.
            switch kind {
            case .fadeIn: return Float(sin(progress * .pi / 2))
            case .fadeOut: return Float(cos(progress * .pi / 2))
            }
        }
    }

    let rawFormat: AVAudioFormat
    private let streamFormat: AVAudioFormat
    /// Ausgabe-Frames je Eingabe-Frame.
    let ratio: Double
    private let converter: AVAudioConverter?
    private let intermediate: AVAudioFormat?
    /// Das zuletzt gelieferte Stück: beim direkten Kopieren der Rest, beim Umrechnen hält es der Converter.
    private var held: AVAudioPCMBuffer?
    private var heldOffset = 0

    /// Bisher abgeholte Frames der Eingabe.
    private(set) var inputFrames: Int64 = 0
    private(set) var outputFrames: Int64 = 0
    /// Die Eingabe ist zu Ende und alles ist ausgegeben.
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
            // Der Converter rechnet nur die Abtastrate um; aus Mono wird danach von Hand Stereo.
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

    /// Ausgabe-Frame, an dem das nächste noch nicht abgeholte Eingabe-Frame zu hören sein wird.
    var outputIndexOfNextInput: Int64 {
        Int64((Double(inputFrames) * ratio).rounded())
    }

    /// Wie viele Frames noch kommen, wenn in der Quelle noch `rawBuffered` Frames liegen und dann Schluss ist.
    func remainingOutput(rawBuffered: Int) -> Int {
        if converter == nil {
            return rawBuffered + (held.map { Int($0.frameLength) - heldOffset } ?? 0)
        }
        return max(0, Int(Int64((Double(inputFrames + Int64(rawBuffered)) * ratio).rounded()) - outputFrames))
    }

    /// Schreibt bis zu `frames` Frames nach `out` ab `offset`. Liefert, wie viele es wurden.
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
                // Der Converter liest aus dem Stück, bis er das nächste verlangt.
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

    /// Kopiert Frames in den Stereo-Ausgang; Mono landet auf beiden Kanälen.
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

/// Das Mischpult: macht aus dem laufenden und dem vorgeladenen Titel einen durchgehenden Audiostrom.
///
/// Es kennt den Titel, der läuft, den, der gerade ausgeblendet wird, und den, der als Nächstes kommt.
/// Am Ende eines Titels schließt der nächste lückenlos an oder wird übergeblendet. Das Pult wartet nie:
/// Fehlt Audio, liefert es weniger und meldet das.
///
/// Nicht threadsicher; wer es benutzt, sorgt dafür, dass immer nur einer zugreift.
final class Mixdown {
    typealias Transition = AudioPlayer.Transition

    /// Ab diesem Frame des gelieferten Puffers ist `token` der laufende Titel, an der Stelle `position`.
    struct Mark: Equatable {
        var frame: Int
        var token: Int
        var position: TimeInterval
    }

    enum State: Equatable {
        case more
        /// Es fehlt Audio (Titel lädt noch); später weiter.
        case starved
        /// Alles gespielt, nichts kommt nach.
        case ended
    }

    struct Output {
        var buffer: AVAudioPCMBuffer?
        var marks: [Mark] = []
        var state: State = .more
        /// `wasInStream`: Der Titel war schon Teil des gelieferten Stroms.
        var failures: [(token: Int, failure: AudioPlayer.Failure, wasInStream: Bool)] = []
        /// Titel, von denen das Pult nichts mehr braucht.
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
    /// Lückenlose Übergänge, die schon im Strang stecken, aber noch nicht ausgegeben sind.
    private var pendingMarks: [(frame: Int64, token: Int, position: TimeInterval)] = []
    private var needsMark = false
    private var hasEnded = false
    private var retired: [Int] = []

    init(format: AVAudioFormat) {
        self.format = format
    }

    // MARK: - Einrichten

    /// Beginnt von vorn mit `deck`, optional mit einem Nachfolger.
    func reset(main deck: Deck?, next: (deck: Deck, transition: Transition)? = nil) {
        main = deck.map(Voice.init)
        fading = nil
        upNext = next
        pendingMarks = []
        needsMark = deck != nil
        hasEnded = false
        retired = []
    }

    /// Legt fest, was nach dem laufenden Titel kommt. Wirkt nur, solange der bisherige Nachfolger noch nicht
    /// begonnen hat (siehe `pendingNextToken`).
    func setNext(_ next: (deck: Deck, transition: Transition)?) {
        upNext = next
    }

    /// Der Nachfolger, solange er noch nicht in den Strom eingegangen ist.
    var pendingNextToken: Int? { upNext?.deck.token }

    // MARK: - Liefern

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
                    message: "Die Audioausgabe nimmt dieses Format nicht an.", isUnsupportedFormat: false
                ), true))
                main = nil
                output.state = .starved
                return output
            }
            voice.strand = strand
        }
        guard var strand = voice.strand else { return output }

        // Überblenden beginnt, sobald vom laufenden Titel nur noch die Blendenlänge übrig ist.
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
                // Nicht über den Beginn der Blende hinaus liefern, damit sie an einer Puffergrenze anfängt.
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

        // Lückenlose Übergänge, die jetzt im Puffer liegen.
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
            // Der neue Titel war kürzer als die Blende: Der Rest des alten läuft allein aus.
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
            // Der laufende Titel ist zu Ende und der nächste konnte nicht nahtlos anschließen.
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

        // Der Titel ist aufgebraucht. Passt der nächste, schließt er im selben Strang lückenlos an.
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
