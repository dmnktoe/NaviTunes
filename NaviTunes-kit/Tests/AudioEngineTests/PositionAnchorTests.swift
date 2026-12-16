import Foundation
import Testing
import AudioEngine

@Suite("Position anchor")
struct PositionAnchorTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("While playing the position runs with the clock")
    func runs() {
        let anchor = PositionAnchor(position: 12, date: start, rate: 1)
        #expect(anchor.position(at: start) == 12)
        #expect(anchor.position(at: start.addingTimeInterval(2.5)) == 14.5)
    }

    @Test("While paused the position stands still")
    func standsStill() {
        let anchor = PositionAnchor(position: 12, date: start, rate: 0)
        #expect(anchor.position(at: start.addingTimeInterval(60)) == 12)
    }

    @Test("Before the anchor's moment the position doesn't run backwards")
    func neverBackwards() {
        let anchor = PositionAnchor(position: 12, date: start, rate: 1)
        #expect(anchor.position(at: start.addingTimeInterval(-5)) == 12)
    }

    @Test("The position stops at the end of the track; an unknown duration doesn't limit it")
    func clampedToDuration() {
        let anchor = PositionAnchor(position: 170, date: start, rate: 1)
        #expect(anchor.position(at: start.addingTimeInterval(30), duration: 180) == 180)
        #expect(anchor.position(at: start.addingTimeInterval(30), duration: 0) == 200)
    }

    @Test("Drift and rate decide whether the anchor needs to move")
    func needsUpdate() {
        let anchor = PositionAnchor(position: 10, date: start, rate: 1)
        let later = start.addingTimeInterval(2)
        #expect(anchor.drift(from: 12.1, at: later) < 0.11)
        #expect(!anchor.needsUpdate(actual: 12.1, rate: 1, at: later, tolerance: 0.25))
        #expect(anchor.needsUpdate(actual: 12.4, rate: 1, at: later, tolerance: 0.25))
        #expect(anchor.needsUpdate(actual: 11.7, rate: 1, at: later, tolerance: 0.25))
        // Paused at the same spot: the rate alone counts.
        #expect(anchor.needsUpdate(actual: 12, rate: 0, at: later, tolerance: 0.25))
    }

    @Test("The zero anchor stands at the start")
    func zero() {
        #expect(PositionAnchor.zero.position(at: Date()) == 0)
    }
}
