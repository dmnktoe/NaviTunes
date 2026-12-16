import Testing
@testable import AudioEngine

/// Zufall mit festem Ausgang, damit die Tests jedes Mal dasselbe prüfen.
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

@Suite("Warteschlange")
struct PlayQueueTests {
    private let ids = ["a", "b", "c", "d", "e"]

    private func tracks(_ queue: PlayQueue) -> [String] { queue.order.map(\.trackID) }

    @Test("Beginnt beim gewählten Titel und spielt die Liste durch")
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
        // Die Titel bleiben stehen; nur läuft keiner mehr.
        #expect(queue.count == 5)
    }

    @Test("Ein ungültiger Startplatz beginnt vorn")
    func invalidStart() {
        var queue = PlayQueue()
        queue.replace(with: ids, startAt: 17)
        #expect(queue.current?.trackID == "a")
    }

    @Test("Leere Warteschlange spielt nichts")
    func empty() {
        var queue = PlayQueue()
        #expect(queue.start() == nil)
        #expect(queue.advance(manually: true) == nil)
        #expect(queue.goBack() == nil)
        queue.replace(with: [])
        #expect(queue.current == nil)
        #expect(queue.isEmpty)
    }

    @Test("Alle wiederholen beginnt nach dem letzten Titel von vorn")
    func repeatAll() {
        var queue = PlayQueue()
        queue.repeatMode = .all
        queue.replace(with: ids, startAt: 4)
        #expect(queue.hasNext)
        #expect(queue.advance(manually: false)?.trackID == "a")
        #expect(queue.goBack()?.trackID == "e")
    }

    @Test("Titel wiederholen gilt am Titelende, nicht für die Taste Weiter")
    func repeatOne() {
        var queue = PlayQueue()
        queue.repeatMode = .one
        queue.replace(with: ids, startAt: 1)
        #expect(queue.advance(manually: false)?.trackID == "b")
        #expect(queue.advance(manually: false)?.trackID == "b")
        #expect(queue.advance(manually: true)?.trackID == "c")
    }

    @Test("Zurück bleibt am Anfang beim ersten Titel")
    func goBack() {
        var queue = PlayQueue()
        queue.replace(with: ids, startAt: 1)
        #expect(queue.goBack()?.trackID == "a")
        #expect(queue.goBack()?.trackID == "a")
    }

    @Test("Zufall: der laufende Titel bleibt, alle anderen kommen genau einmal")
    func shuffleKeepsCurrent() {
        var random = FixedRandom(seed: 7)
        var queue = PlayQueue()
        queue.replace(with: ids, startAt: 3, using: &random)
        queue.setShuffled(true, using: &random)
        #expect(queue.isShuffled)
        #expect(queue.current?.trackID == "d")
        #expect(queue.currentIndex == 0)
        #expect(tracks(queue).sorted() == ids)
        #expect(tracks(queue) != ["d", "a", "b", "c", "e"], "mit diesem Startwert muss gemischt sein")

        // Ausschalten: weiter in der Reihenfolge der Quelle, ab dem laufenden Titel.
        queue.advance(manually: true, using: &random)
        let playing = queue.current
        queue.setShuffled(false, using: &random)
        #expect(tracks(queue) == ids)
        #expect(queue.current == playing)
    }

    @Test("Neue Liste bei eingeschaltetem Zufall beginnt mit dem gewählten Titel")
    func replaceWhileShuffled() {
        var random = FixedRandom(seed: 3)
        var queue = PlayQueue()
        queue.setShuffled(true, using: &random)
        queue.replace(with: ids, startAt: 4, using: &random)
        #expect(queue.current?.trackID == "e")
        #expect(queue.currentIndex == 0)
        #expect(tracks(queue).sorted() == ids)
    }

    @Test("Zufall mit Wiederholen mischt jede Runde neu und beginnt nicht mit dem letzten Titel", arguments: 1...20)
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

    @Test("Als Nächstes spielen fügt hinter dem laufenden Titel ein")
    func insertNext() {
        var queue = PlayQueue()
        queue.replace(with: ids, startAt: 1)
        queue.insertNext(["x", "y"])
        #expect(tracks(queue) == ["a", "b", "x", "y", "c", "d", "e"])
        #expect(queue.current?.trackID == "b")
        #expect(queue.advance(manually: false)?.trackID == "x")
    }

    @Test("Als Nächstes spielen gilt auch bei Zufall und bleibt nach dem Ausschalten an seinem Platz")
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

    @Test("Anhängen und in leere Warteschlange einfügen")
    func appendAndInsertIntoEmpty() {
        var queue = PlayQueue()
        queue.insertNext(["a"])
        queue.append(["b"])
        #expect(queue.current == nil)
        #expect(queue.start()?.trackID == "a")
        #expect(queue.upcoming.map(\.trackID) == ["b"])
    }

    @Test("Derselbe Titel darf mehrfach in der Warteschlange stehen")
    func duplicates() {
        var queue = PlayQueue()
        queue.replace(with: ["a", "a", "b"])
        #expect(Set(queue.order.map(\.id)).count == 3)
        #expect(queue.advance(manually: false)?.trackID == "a")
        #expect(queue.currentIndex == 1)
    }

    @Test("Entfernen lässt den laufenden Titel stehen und hält den Platz richtig")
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

    @Test("Kommende Titel entfernen und springen")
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

    @Test("Vorschau auf den nächsten Titel stimmt mit dem Weiterschalten überein")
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

    @Test("Vorschau über das Ende einer zufälligen Runde hinaus legt die nächste Runde fest")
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
            // Nur geschaut: Es läuft noch derselbe Titel in derselben Folge.
            #expect(queue.current == last)
            #expect(queue.order == before)
            #expect(peeked != nil && peeked != last)
            // Mehrmals schauen ändert nichts mehr.
            #expect(queue.peekNext(using: &generator) == peeked)
            #expect(queue.advance(manually: false, using: &generator) == peeked)
            #expect(Set(queue.order) == Set(before))
        }
    }

    @Test("Ändert sich die Warteschlange, gilt eine frühere Vorschau nicht mehr")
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
        // Danach beginnt die neue Runde, und zwar mit allen sechs Titeln.
        let next = queue.peekNext(using: &generator)
        #expect(queue.advance(manually: false, using: &generator) == next)
        #expect(queue.count == 6)
        #expect(Set(queue.order.map(\.trackID)) == ["a", "b", "c", "d", "e", "x"])
    }
}
