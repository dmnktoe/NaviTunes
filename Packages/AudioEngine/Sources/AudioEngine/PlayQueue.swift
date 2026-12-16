/// Die Warteschlange: welche Titel in welcher Reihenfolge gespielt werden.
///
/// Reine Logik ohne Audio. Die Liste hat immer zwei Reihenfolgen: die der Quelle (`list`, so wie die
/// Titel hineinkamen) und die Abspielreihenfolge (`order`). Ohne Zufallswiedergabe sind beide gleich.
public struct PlayQueue: Sendable, Equatable {
    /// Ein Platz in der Warteschlange. Derselbe Titel darf mehrfach vorkommen, deshalb die eigene Kennung.
    public struct Entry: Sendable, Hashable, Identifiable {
        public let id: Int
        public let trackID: String
    }

    public enum RepeatMode: String, Sendable, CaseIterable, Codable {
        case off
        /// Nach dem letzten Titel beginnt die Warteschlange von vorn.
        case all
        /// Der laufende Titel wiederholt sich, bis man weiterschaltet.
        case one
    }

    private var list: [Entry] = []
    /// Abspielreihenfolge.
    public private(set) var order: [Entry] = [] {
        didSet { nextRound = nil }
    }
    /// Die schon ausgeloste Folge der nächsten Runde (nur bei „Alle wiederholen“ mit Zufallswiedergabe).
    private var nextRound: [Entry]?
    /// Platz des laufenden Titels in `order`.
    public private(set) var currentIndex: Int?
    public var repeatMode: RepeatMode = .off
    public private(set) var isShuffled = false
    private var nextID = 0

    public init() {}

    public var isEmpty: Bool { order.isEmpty }
    public var count: Int { order.count }

    public var current: Entry? {
        currentIndex.map { order[$0] }
    }

    /// Was nach dem laufenden Titel kommt (ohne Wiederholung von vorn).
    public var upcoming: ArraySlice<Entry> {
        guard let currentIndex else { return order[...] }
        return order[(currentIndex + 1)...]
    }

    // MARK: - Füllen

    /// Ersetzt die Warteschlange.
    /// - Parameter index: dieser Titel läuft zuerst; `nil` beginnt vorn (bei Zufallswiedergabe mit irgendeinem).
    public mutating func replace(with trackIDs: [String], startAt index: Int? = nil) {
        var generator = SystemRandomNumberGenerator()
        replace(with: trackIDs, startAt: index, using: &generator)
    }

    public mutating func replace(with trackIDs: [String], startAt index: Int?, using generator: inout some RandomNumberGenerator) {
        list = makeEntries(trackIDs)
        order = list
        let start = index.flatMap { list.indices.contains($0) ? $0 : nil }
        if isShuffled {
            shuffleOrder(keepingFirst: start.map { list[$0] }, using: &generator)
            currentIndex = order.isEmpty ? nil : 0
        } else {
            currentIndex = order.isEmpty ? nil : (start ?? 0)
        }
    }

    private mutating func makeEntries(_ trackIDs: [String]) -> [Entry] {
        trackIDs.map { trackID in
            nextID += 1
            return Entry(id: nextID, trackID: trackID)
        }
    }

    /// Fügt Titel direkt hinter dem laufenden ein. Liefert die neuen Plätze.
    @discardableResult
    public mutating func insertNext(_ trackIDs: [String]) -> [Entry] {
        let entries = makeEntries(trackIDs)
        guard !entries.isEmpty else { return [] }
        if let current {
            let position = list.firstIndex(of: current).map { $0 + 1 } ?? list.count
            list.insert(contentsOf: entries, at: position)
            order.insert(contentsOf: entries, at: (currentIndex ?? -1) + 1)
        } else {
            list.insert(contentsOf: entries, at: 0)
            order.insert(contentsOf: entries, at: 0)
        }
        return entries
    }

    /// Hängt Titel ans Ende.
    @discardableResult
    public mutating func append(_ trackIDs: [String]) -> [Entry] {
        let entries = makeEntries(trackIDs)
        list.append(contentsOf: entries)
        order.append(contentsOf: entries)
        return entries
    }

    /// Entfernt Plätze. Der laufende Titel bleibt, auch wenn er genannt ist.
    public mutating func remove(_ ids: Set<Int>) {
        let current = current
        let doomed = ids.subtracting(current.map { [$0.id] } ?? [])
        guard !doomed.isEmpty else { return }
        list.removeAll { doomed.contains($0.id) }
        order.removeAll { doomed.contains($0.id) }
        currentIndex = current.flatMap { order.firstIndex(of: $0) }
    }

    /// Entfernt alles, was nach dem laufenden Titel käme.
    public mutating func removeUpcoming() {
        remove(Set(upcoming.map(\.id)))
    }

    public mutating func removeAll() {
        list = []
        order = []
        currentIndex = nil
    }

    // MARK: - Reihenfolge

    public mutating func setShuffled(_ shuffled: Bool) {
        var generator = SystemRandomNumberGenerator()
        setShuffled(shuffled, using: &generator)
    }

    /// Schaltet die Zufallswiedergabe um. Der laufende Titel läuft weiter: Beim Einschalten kommt alles andere
    /// in zufälliger Folge danach, beim Ausschalten geht es in der Reihenfolge der Quelle weiter.
    public mutating func setShuffled(_ shuffled: Bool, using generator: inout some RandomNumberGenerator) {
        guard shuffled != isShuffled else { return }
        isShuffled = shuffled
        let current = current
        if shuffled {
            shuffleOrder(keepingFirst: current, using: &generator)
            currentIndex = current == nil ? nil : 0
        } else {
            order = list
            currentIndex = current.flatMap { order.firstIndex(of: $0) }
        }
    }

    private mutating func shuffleOrder(keepingFirst first: Entry?, using generator: inout some RandomNumberGenerator) {
        var rest = list
        if let first, let index = rest.firstIndex(of: first) {
            rest.remove(at: index)
            rest.shuffle(using: &generator)
            order = [first] + rest
        } else {
            rest.shuffle(using: &generator)
            order = rest
        }
    }

    // MARK: - Weiterschalten

    /// Beginnt vorn, wenn noch nichts läuft.
    @discardableResult
    public mutating func start() -> Entry? {
        if currentIndex == nil, !order.isEmpty { currentIndex = 0 }
        return current
    }

    @discardableResult
    public mutating func advance(manually: Bool) -> Entry? {
        var generator = SystemRandomNumberGenerator()
        return advance(manually: manually, using: &generator)
    }

    /// Schaltet zum nächsten Titel.
    /// - Parameter manually: `true` für die Taste „Weiter“, `false` am Ende eines Titels. „Titel wiederholen“
    ///   gilt nur am Ende eines Titels; wer weiterschaltet, will weiter.
    /// - Returns: was jetzt läuft; `nil` am Ende der Warteschlange.
    @discardableResult
    public mutating func advance(manually: Bool, using generator: inout some RandomNumberGenerator) -> Entry? {
        guard let index = currentIndex else { return nil }
        if !manually, repeatMode == .one { return order[index] }
        if index + 1 < order.count {
            currentIndex = index + 1
            return current
        }
        guard repeatMode == .all else {
            currentIndex = nil
            return nil
        }
        order = upcomingRound(using: &generator)
        currentIndex = 0
        return current
    }

    public mutating func peekNext() -> Entry? {
        var generator = SystemRandomNumberGenerator()
        return peekNext(using: &generator)
    }

    /// Was am Ende des laufenden Titels von selbst als Nächstes käme, ohne weiterzuschalten.
    /// Beginnt danach eine neue Runde mit Zufallswiedergabe, wird deren Folge hier schon ausgelost,
    /// damit `advance` später genau diesen Titel liefert.
    public mutating func peekNext(using generator: inout some RandomNumberGenerator) -> Entry? {
        guard let index = currentIndex else { return nil }
        if repeatMode == .one { return order[index] }
        if index + 1 < order.count { return order[index + 1] }
        guard repeatMode == .all else { return nil }
        return upcomingRound(using: &generator).first
    }

    private mutating func upcomingRound(using generator: inout some RandomNumberGenerator) -> [Entry] {
        if let nextRound { return nextRound }
        var round = order
        if isShuffled, round.count > 1, let last = order.last {
            // Neue Runde, neue Folge; nur nicht gleich wieder derselbe Titel.
            round.shuffle(using: &generator)
            if round[0] == last {
                round.swapAt(0, Int.random(in: 1..<round.count, using: &generator))
            }
        }
        nextRound = round
        return round
    }

    /// Schaltet zum vorigen Titel. Am Anfang bleibt es beim ersten, außer die Warteschlange wiederholt sich.
    @discardableResult
    public mutating func goBack() -> Entry? {
        guard let index = currentIndex else { return nil }
        if index > 0 {
            currentIndex = index - 1
        } else if repeatMode == .all {
            currentIndex = order.count - 1
        }
        return current
    }

    /// Springt zu einem Platz der Warteschlange.
    @discardableResult
    public mutating func jump(to id: Int) -> Entry? {
        guard let index = order.firstIndex(where: { $0.id == id }) else { return nil }
        currentIndex = index
        return current
    }

    /// `true`, wenn „Weiter“ noch etwas zu spielen fände.
    public var hasNext: Bool {
        guard let currentIndex else { return false }
        return currentIndex + 1 < order.count || repeatMode == .all
    }
}
