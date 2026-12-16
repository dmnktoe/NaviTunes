import AVFoundation
import Foundation
import Testing
@testable import AudioEngine

@Suite("Rebuffering")
struct StartGateTests {
    @Test("At the start the output starts as soon as anything is queued")
    func startsAtOnce() {
        var gate = StartGate()
        let start1 = gate.allowsStart(queued: 0, ahead: 10, isComplete: false)
        #expect(!start1)
        let start2 = gate.allowsStart(queued: 0.25, ahead: 0, isComplete: false)
        #expect(start2)
    }

    @Test("After running dry it waits until two seconds are ready")
    func waitsAfterRunningDry() {
        var gate = StartGate()
        gate.ranDry()
        #expect(gate.isRebuffering)
        let start3 = gate.allowsStart(queued: 0.25, ahead: 0.5, isComplete: false)
        #expect(!start3)
        let start4 = gate.allowsStart(queued: 1.5, ahead: 0.25, isComplete: false)
        #expect(!start4)
        #expect(gate.isRebuffering)
        let start5 = gate.allowsStart(queued: 1.5, ahead: 0.5, isComplete: false)
        #expect(start5)
        #expect(!gate.isRebuffering)
        // Running again: only running dry once more makes it wait.
        let start6 = gate.allowsStart(queued: 0.1, ahead: 0, isComplete: false)
        #expect(start6)
    }

    @Test("After running dry it starts at once if the rest of the song is all there")
    func startsWhenComplete() {
        var gate = StartGate()
        gate.ranDry()
        let start7 = gate.allowsStart(queued: 0.3, ahead: 0, isComplete: true)
        #expect(start7)
        gate.ranDry()
        let start8 = gate.allowsStart(queued: 0, ahead: 0, isComplete: true)
        #expect(!start8)
    }
}

@Suite("Buffer")
struct BufferTests {
    /// What `Mixdown.bufferedAhead()` said at three points.
    struct Readings: Sendable {
        var partial: (seconds: TimeInterval, isComplete: Bool)
        var whole: (seconds: TimeInterval, isComplete: Bool)
        var afterRendering: (seconds: TimeInterval, isComplete: Bool)
        var empty: (seconds: TimeInterval, isComplete: Bool)
    }

    @Test("The mixer reports how much of the song is decoded and whether that is all")
    func bufferedAhead() async throws {
        let readings = try await onThread {
            let data = try Fixture.data("gap-a.flac")
            let source = TrickleSource(data: data, initiallyAvailable: data.count / 2)
            let deck = Deck(token: 1, source: source, fileExtension: "flac", wake: {})
            deck.start()
            let deadline = Date().addingTimeInterval(5)
            while deck.status().bufferedFrames == 0, Date() < deadline { Thread.sleep(forTimeInterval: 0.002) }
            // Whatever the first half holds is decoded by now.
            Thread.sleep(forTimeInterval: 0.2)
            let mixdown = Mixdown(format: streamFormat(44_100))
            mixdown.reset(main: deck)
            let partial = mixdown.bufferedAhead()

            source.deliverAll()
            try waitDecoded(deck)
            let whole = mixdown.bufferedAhead()
            _ = mixdown.render(frames: 44_100)
            let afterRendering = mixdown.bufferedAhead()
            mixdown.reset(main: nil)
            return Readings(partial: partial, whole: whole, afterRendering: afterRendering, empty: mixdown.bufferedAhead())
        }
        #expect(!readings.partial.isComplete)
        // How much of the first half decodes depends on how far Core Audio's FLAC parser reads ahead
        // (on the CI Mac: nothing until more arrives), so only the upper bound is certain.
        #expect(readings.partial.seconds < 2.9)
        // The test file lasts three seconds.
        #expect(readings.whole.isComplete)
        #expect(abs(readings.whole.seconds - 3) < 0.001)
        #expect(readings.afterRendering.isComplete)
        #expect(abs(readings.afterRendering.seconds - 2) < 0.3)
        #expect(readings.empty.isComplete)
        #expect(readings.empty.seconds == 0)
    }
}

@Suite("Deck")
struct DeckTests {
    struct Outcome: Sendable {
        var reachedEnd: Bool
        var bufferedFrames: Int
        var startPosition: TimeInterval
        var available: Int
    }

    @Test("Seeking wakes a deck that waits for bytes it no longer needs")
    func seekWakesWaitingDeck() async throws {
        let data = try Fixture.data("tone.wav")
        let outcome = try await onThread {
            // The first quarter and the second half are here; the second quarter never arrives.
            let source = TrickleSource(data: data, initiallyAvailable: data.count / 4, tailAvailable: data.count / 2)
            let deck = Deck(token: 1, source: source, fileExtension: "wav", wake: {})
            deck.start()
            let started = Date().addingTimeInterval(5)
            while deck.status().bufferedFrames == 0, Date() < started { Thread.sleep(forTimeInterval: 0.002) }
            // By now the deck waits for the second quarter.
            Thread.sleep(forTimeInterval: 0.2)
            // 1.6 of 2 seconds lies in the second half.
            deck.seek(to: 1.6)
            let deadline = Date().addingTimeInterval(5)
            while !deck.status().reachedEnd, deck.status().failure == nil, Date() < deadline {
                Thread.sleep(forTimeInterval: 0.002)
            }
            let status = deck.status()
            deck.cancel()
            return Outcome(
                reachedEnd: status.reachedEnd, bufferedFrames: status.bufferedFrames,
                startPosition: deck.startPosition, available: source.availableBytes
            )
        }
        #expect(outcome.reachedEnd)
        // The last 0.4 seconds, sample for sample.
        #expect(outcome.bufferedFrames == 17_640)
        #expect(outcome.startPosition == 1.6)
        #expect(outcome.available == data.count / 4)
    }

    @Test("A wake-up without a seek costs nothing")
    func strayInterrupt() async throws {
        let expected = try reference("tone.flac")
        let samples = try await onThread {
            let data = try Fixture.data("tone.flac")
            let source = TrickleSource(data: data, initiallyAvailable: data.count / 3)
            let deck = Deck(token: 1, source: source, fileExtension: "flac", wake: {})
            deck.start()
            let deadline = Date().addingTimeInterval(5)
            while deck.status().bufferedFrames == 0, Date() < deadline { Thread.sleep(forTimeInterval: 0.002) }
            Thread.sleep(forTimeInterval: 0.2)
            // As if a seek had just missed the read: the deck continues where it was.
            source.interrupt()
            Thread.sleep(forTimeInterval: 0.1)
            source.deliverAll()
            try waitDecoded(deck)
            var samples: [Float] = []
            while let chunk = deck.pop() {
                samples.append(contentsOf: UnsafeBufferPointer(start: chunk.floatChannelData![0], count: Int(chunk.frameLength)))
            }
            deck.cancel()
            return samples
        }
        #expect(samples == expected)
    }
}
