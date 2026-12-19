import Testing
@testable import AudioEngine

struct FixedRandom: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite("Queue")
struct PlayQueueTests {
    private let ids = ["a", "b", "c", "d", "e"]

    private func tracks(_ queue: PlayQueue) -> [String] { queue.order.map(\.trackID) }

    @Test("Starts at the chosen song and plays through the list")
    func playsThrough() {
        var queue = PlayQueue()
        queue.replace(with: ids, startAt: 2)
        #expect(queue.current?.trackID == "c")
        #expect(queue.upcoming.map(\.trackID) == ["d", "e"])
        #expect(queue.advance(manually: false)?.trackID == "d")
        #expect(queue.advance(manually: false)?.trackID == "e")
        #expect(queue.hasNext == false)
        #expect(queue.advance(manually: false) == nil)
        #expect(queue.current == nil)
        #expect(queue.count == 5)
    }

    @Test("Opening a playlist without an explicit start respects shuffle")
    func playlistPlaybackWithoutExplicitStart() {
        var random = FixedRandom(seed: 7)
        var queue = PlayQueue()
        queue.replace(with: ids, startAt: nil, using: &random)
        #expect(queue.current?.trackID == ids.first)
        #expect(tracks(queue) == ids)

        queue.setShuffled(true, using: &random)
        let startingTracks = Set((0..<8).compactMap { _ in
            queue.replace(with: ids, startAt: nil, using: &random)
            #expect(tracks(queue).sorted() == ids)
            return queue.current?.trackID
        })
        #expect(startingTracks.count > 1)
    }

    @Test("An invalid start index starts at the beginning")
    func invalidStart() {
        var queue = PlayQueue()
        queue.replace(with: ids, startAt: 17)
        #expect(queue.current?.trackID == "a")
    }

    @Test("An empty queue plays nothing")
    func empty() {
        var queue = PlayQueue()
        #expect(queue.start() == nil)
        #expect(queue.advance(manually: true) == nil)
        #expect(queue.goBack() == nil)
        queue.replace(with: [])
        #expect(queue.current == nil)
        #expect(queue.isEmpty)
    }

    @Test("Repeat All starts over after the last song")
    func repeatAll() {
        var queue = PlayQueue()
        queue.repeatMode = .all
        queue.replace(with: ids, startAt: 4)
        #expect(queue.hasNext)
        #expect(queue.advance(manually: false)?.trackID == "a")
        #expect(queue.goBack()?.trackID == "e")
    }

    @Test("Repeat One applies at the end of a song, not to the Next button")
    func repeatOne() {
        var queue = PlayQueue()
        queue.repeatMode = .one
        queue.replace(with: ids, startAt: 1)
        #expect(queue.advance(manually: false)?.trackID == "b")
        #expect(queue.advance(manually: false)?.trackID == "b")
        #expect(queue.advance(manually: true)?.trackID == "c")
    }

    @Test("Previous stays on the first song at the start")
    func goBack() {
        var queue = PlayQueue()
        queue.replace(with: ids, startAt: 1)
        #expect(queue.goBack()?.trackID == "a")
        #expect(queue.goBack()?.trackID == "a")
    }

    @Test("Shuffle: the current song stays, all others come exactly once")
    func shuffleKeepsCurrent() {
        var random = FixedRandom(seed: 7)
        var queue = PlayQueue()
        queue.replace(with: ids, startAt: 3, using: &random)
        queue.setShuffled(true, using: &random)
        #expect(queue.isShuffled)
        #expect(queue.current?.trackID == "d")
        #expect(queue.currentIndex == 0)
        #expect(tracks(queue).sorted() == ids)
        #expect(tracks(queue) != ["d", "a", "b", "c", "e"], "with this seed the order must be shuffled")

        queue.advance(manually: true, using: &random)
        let playing = queue.current
        queue.setShuffled(false, using: &random)
        #expect(tracks(queue) == ids)
        #expect(queue.current == playing)
    }

    @Test("A new list with shuffle on starts with the chosen song")
    func replaceWhileShuffled() {
        var random = FixedRandom(seed: 3)
        var queue = PlayQueue()
        queue.setShuffled(true, using: &random)
        queue.replace(with: ids, startAt: 4, using: &random)
        #expect(queue.current?.trackID == "e")
        #expect(queue.currentIndex == 0)
        #expect(tracks(queue).sorted() == ids)
    }

    @Test("Shuffle with repeat reshuffles every round and doesn't start with the last song", arguments: 1...20)
    func shuffledRounds(seed: Int) {
        var random = FixedRandom(seed: UInt64(seed))
        var queue = PlayQueue()
        queue.repeatMode = .all
        queue.setShuffled(true, using: &random)
        queue.replace(with: ids, startAt: nil, using: &random)
        for _ in 1..<ids.count { queue.advance(manually: false, using: &random) }
        let last = queue.current
        let next = queue.advance(manually: false, using: &random)
        #expect(next != nil)
        #expect(next != last)
        #expect(queue.currentIndex == 0)
        #expect(tracks(queue).sorted() == ids)
    }

    @Test("Previous at the start of a new shuffled round goes back to the song that played before", arguments: 1...20)
    func goBackAcrossShuffledRounds(seed: Int) {
        var random = FixedRandom(seed: UInt64(seed))
        var queue = PlayQueue()
        queue.repeatMode = .all
        queue.setShuffled(true, using: &random)
        queue.replace(with: ids, startAt: nil, using: &random)
        for _ in 1..<ids.count { queue.advance(manually: false, using: &random) }
        let last = queue.current
        let finishedRound = queue.order
        let first = queue.advance(manually: false, using: &random)
        let newRound = queue.order

        #expect(queue.goBack() == last)
        #expect(queue.order == finishedRound)
        #expect(queue.currentIndex == ids.count - 1)
        #expect(queue.advance(manually: false, using: &random) == first)
        #expect(queue.order == newRound)
    }

    @Test("Previous at the start of a round after changing the queue stays in the current round")
    func goBackAfterChange() {
        var random = FixedRandom(seed: 9)
        var queue = PlayQueue()
        queue.repeatMode = .all
        queue.setShuffled(true, using: &random)
        queue.replace(with: ids, startAt: nil, using: &random)
        for _ in 0..<ids.count { queue.advance(manually: false, using: &random) }
        queue.append(["x"])
        let order = queue.order
        #expect(queue.goBack() == order.last)
        #expect(queue.order == order)
    }

    @Test("Play Next inserts after the current song")
    func insertNext() {
        var queue = PlayQueue()
        queue.replace(with: ids, startAt: 1)
        queue.insertNext(["x", "y"])
        #expect(tracks(queue) == ["a", "b", "x", "y", "c", "d", "e"])
        #expect(queue.current?.trackID == "b")
        #expect(queue.advance(manually: false)?.trackID == "x")
    }

    @Test("Play Next also works with shuffle and keeps its place after turning shuffle off")
    func insertNextWhileShuffled() {
        var random = FixedRandom(seed: 11)
        var queue = PlayQueue()
        queue.replace(with: ids, startAt: 2, using: &random)
        queue.setShuffled(true, using: &random)
        queue.insertNext(["x"])
        #expect(queue.upcoming.first?.trackID == "x")
        queue.setShuffled(false, using: &random)
        #expect(tracks(queue) == ["a", "b", "c", "x", "d", "e"])
    }

    @Test("Appending and inserting into an empty queue")
    func appendAndInsertIntoEmpty() {
        var queue = PlayQueue()
        queue.insertNext(["a"])
        queue.append(["b"])
        #expect(queue.current == nil)
        #expect(queue.start()?.trackID == "a")
        #expect(queue.upcoming.map(\.trackID) == ["b"])
    }

    @Test("The same song may appear in the queue more than once")
    func duplicates() {
        var queue = PlayQueue()
        queue.replace(with: ["a", "a", "b"])
        #expect(Set(queue.order.map(\.id)).count == 3)
        #expect(queue.advance(manually: false)?.trackID == "a")
        #expect(queue.currentIndex == 1)
    }

    @Test("Removing keeps the current song and its index correct")
    func remove() {
        var queue = PlayQueue()
        queue.replace(with: ids, startAt: 2)
        let all = Set(queue.order.map(\.id))
        let first = queue.order[0].id
        queue.remove([first])
        #expect(tracks(queue) == ["b", "c", "d", "e"])
        #expect(queue.current?.trackID == "c")
        #expect(queue.currentIndex == 1)

        queue.remove(all)
        #expect(tracks(queue) == ["c"])
        #expect(queue.currentIndex == 0)
    }

    @Test("Removing upcoming songs and jumping")
    func removeUpcomingAndJump() {
        var queue = PlayQueue()
        queue.replace(with: ids)
        let target = queue.order[3]
        #expect(queue.jump(to: target.id)?.trackID == "d")
        #expect(queue.jump(to: -1) == nil)
        #expect(queue.current?.trackID == "d")
        queue.removeUpcoming()
        #expect(tracks(queue) == ["a", "b", "c", "d"])
        queue.removeAll()
        #expect(queue.isEmpty)
        #expect(queue.current == nil)
    }

    @Test("The preview of the next song matches advancing")
    func peekMatchesAdvance() {
        var queue = PlayQueue()
        #expect(queue.peekNext() == nil)
        queue.replace(with: ids, startAt: 3)
        #expect(queue.peekNext()?.trackID == "e")
        #expect(queue.current?.trackID == "d")
        queue.advance(manually: false)
        #expect(queue.peekNext() == nil)

        queue.repeatMode = .all
        #expect(queue.peekNext()?.trackID == "a")
        queue.repeatMode = .one
        #expect(queue.peekNext()?.trackID == "e")
        #expect(queue.advance(manually: false)?.trackID == "e")
    }

    @Test("A preview past the end of a shuffled round fixes the next round")
    func peekAcrossShuffledRounds() {
        for seed in UInt64(1)...40 {
            var generator = FixedRandom(seed: seed)
            var queue = PlayQueue()
            queue.repeatMode = .all
            queue.setShuffled(true, using: &generator)
            queue.replace(with: ids, startAt: nil, using: &generator)
            for _ in 0..<4 { queue.advance(manually: false, using: &generator) }
            let last = queue.current
            let before = queue.order

            let peeked = queue.peekNext(using: &generator)
            #expect(queue.current == last)
            #expect(queue.order == before)
            #expect(peeked != nil && peeked != last)
            #expect(queue.peekNext(using: &generator) == peeked)
            #expect(queue.advance(manually: false, using: &generator) == peeked)
            #expect(Set(queue.order) == Set(before))
        }
    }

    @Test("When the queue changes, an earlier preview no longer applies")
    func peekFollowsChanges() {
        var generator = FixedRandom(seed: 5)
        var queue = PlayQueue()
        queue.repeatMode = .all
        queue.setShuffled(true, using: &generator)
        queue.replace(with: ids, startAt: nil, using: &generator)
        for _ in 0..<4 { queue.advance(manually: false, using: &generator) }
        _ = queue.peekNext(using: &generator)

        queue.insertNext(["x"])
        #expect(queue.peekNext(using: &generator)?.trackID == "x")
        #expect(queue.advance(manually: false, using: &generator)?.trackID == "x")
        let next = queue.peekNext(using: &generator)
        #expect(queue.advance(manually: false, using: &generator) == next)
        #expect(queue.count == 6)
        #expect(Set(queue.order.map(\.trackID)) == ["a", "b", "c", "d", "e", "x"])
    }
}

