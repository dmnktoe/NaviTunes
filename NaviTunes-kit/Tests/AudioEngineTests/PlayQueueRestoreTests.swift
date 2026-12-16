import Testing
@testable import AudioEngine

@Suite("Queue: restoring after a restart")
struct PlayQueueRestoreTests {
    private func tracks(_ entries: [PlayQueue.Entry]) -> [String] { entries.map(\.trackID) }

    @Test("Order, current track and source order come back")
    func restoresShuffled() {
        var queue = PlayQueue()
        queue.restore(order: ["c", "a", "b"], source: ["a", "b", "c"], currentIndex: 1, shuffled: true)
        #expect(tracks(queue.order) == ["c", "a", "b"])
        #expect(tracks(queue.sourceOrder) == ["a", "b", "c"])
        #expect(queue.current?.trackID == "a")
        #expect(queue.isShuffled)
        // Turning shuffle off continues in the source order after the current track.
        queue.setShuffled(false)
        #expect(tracks(queue.order) == ["a", "b", "c"])
        #expect(queue.current?.trackID == "a")
        #expect(queue.upcoming.map(\.trackID) == ["b", "c"])
    }

    @Test("A saved queue survives a round trip through its track IDs")
    func roundTrip() {
        var generator = FixedRandom(seed: 7)
        var original = PlayQueue()
        original.setShuffled(true, using: &generator)
        original.replace(with: ["a", "b", "a", "c", "d"], startAt: 2, using: &generator)
        original.advance(manually: true)

        var restored = PlayQueue()
        restored.restore(
            order: tracks(original.order), source: tracks(original.sourceOrder),
            currentIndex: original.currentIndex, shuffled: original.isShuffled
        )
        #expect(tracks(restored.order) == tracks(original.order))
        #expect(tracks(restored.sourceOrder) == tracks(original.sourceOrder))
        #expect(restored.currentIndex == original.currentIndex)
        // Each slot is one entry in both orders, also for a track that appears twice.
        #expect(Set(restored.order.map(\.id)) == Set(restored.sourceOrder.map(\.id)))
    }

    @Test("A source order that doesn't match falls back to the playback order")
    func mismatchedSource() {
        var queue = PlayQueue()
        queue.restore(order: ["a", "b", "c"], source: ["a", "x", "c"], currentIndex: 0, shuffled: true)
        #expect(tracks(queue.sourceOrder) == ["a", "b", "c"])
        queue.restore(order: ["a", "b"], source: ["a"], currentIndex: 0, shuffled: true)
        #expect(tracks(queue.sourceOrder) == ["a", "b"])
    }

    @Test("Without shuffle the source order is the playback order")
    func unshuffled() {
        var queue = PlayQueue()
        queue.restore(order: ["a", "b", "c"], source: ["c", "b", "a"], currentIndex: 2, shuffled: false)
        #expect(tracks(queue.sourceOrder) == ["a", "b", "c"])
        #expect(queue.current?.trackID == "c")
        #expect(!queue.isShuffled)
    }

    @Test("An invalid index starts at the beginning; an empty queue has no current track")
    func edges() {
        var queue = PlayQueue()
        queue.restore(order: ["a", "b"], source: nil, currentIndex: 9, shuffled: false)
        #expect(queue.current?.trackID == "a")
        queue.restore(order: ["a", "b"], source: nil, currentIndex: nil, shuffled: false)
        #expect(queue.current?.trackID == "a")
        queue.restore(order: [], source: nil, currentIndex: 0, shuffled: false)
        #expect(queue.current == nil)
        #expect(queue.isEmpty)
    }

    @Test("Entries added after restoring get new identifiers")
    func freshIdentifiers() {
        var queue = PlayQueue()
        queue.restore(order: ["a", "b"], source: nil, currentIndex: 0, shuffled: false)
        let added = queue.append(["c"])
        let ids = queue.order.map(\.id)
        #expect(Set(ids).count == ids.count)
        #expect(queue.order.last == added.first)
    }
}
