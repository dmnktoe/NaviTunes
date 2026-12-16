public struct PlayQueue: Sendable, Equatable {
    public struct Entry: Sendable, Hashable, Identifiable {
        public let id: Int
        public let trackID: String
    }

    public enum RepeatMode: String, Sendable, CaseIterable, Codable {
        case off
        case all
        case one
    }

    private var list: [Entry] = []
    public private(set) var order: [Entry] = [] {
        didSet {
            nextRound = nil
            previousRound = nil
        }
    }
    private var nextRound: [Entry]?
    private var previousRound: [Entry]?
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

    public var upcoming: ArraySlice<Entry> {
        guard let currentIndex else { return order[...] }
        return order[(currentIndex + 1)...]
    }

    // MARK: - Filling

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

    @discardableResult
    public mutating func append(_ trackIDs: [String]) -> [Entry] {
        let entries = makeEntries(trackIDs)
        list.append(contentsOf: entries)
        order.append(contentsOf: entries)
        return entries
    }

    public mutating func remove(_ ids: Set<Int>) {
        let current = current
        let doomed = ids.subtracting(current.map { [$0.id] } ?? [])
        guard !doomed.isEmpty else { return }
        list.removeAll { doomed.contains($0.id) }
        order.removeAll { doomed.contains($0.id) }
        currentIndex = current.flatMap { order.firstIndex(of: $0) }
    }

    public mutating func removeUpcoming() {
        remove(Set(upcoming.map(\.id)))
    }

    public mutating func removeAll() {
        list = []
        order = []
        currentIndex = nil
    }

    public var sourceOrder: [Entry] { list }

    public mutating func restore(order trackIDs: [String], source sourceTrackIDs: [String]?, currentIndex index: Int?, shuffled: Bool) {
        let entries = makeEntries(trackIDs)
        var source = entries
        if shuffled, let sourceTrackIDs, sourceTrackIDs.count == entries.count {
            var unused = Dictionary(grouping: entries) { $0.trackID }
            var matched: [Entry] = []
            for trackID in sourceTrackIDs {
                guard var candidates = unused[trackID], !candidates.isEmpty else { break }
                matched.append(candidates.removeFirst())
                unused[trackID] = candidates
            }
            if matched.count == entries.count { source = matched }
        }
        list = source
        order = entries
        isShuffled = shuffled
        if entries.isEmpty {
            currentIndex = nil
        } else if let index, entries.indices.contains(index) {
            currentIndex = index
        } else {
            currentIndex = 0
        }
    }

    // MARK: - Order

    public mutating func setShuffled(_ shuffled: Bool) {
        var generator = SystemRandomNumberGenerator()
        setShuffled(shuffled, using: &generator)
    }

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

    // MARK: - Advancing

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
        let finished = order
        order = upcomingRound(using: &generator)
        previousRound = finished
        currentIndex = 0
        return current
    }

    public mutating func peekNext() -> Entry? {
        var generator = SystemRandomNumberGenerator()
        return peekNext(using: &generator)
    }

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
            round.shuffle(using: &generator)
            if round[0] == last {
                round.swapAt(0, Int.random(in: 1..<round.count, using: &generator))
            }
        }
        nextRound = round
        return round
    }

    @discardableResult
    public mutating func goBack() -> Entry? {
        guard let index = currentIndex else { return nil }
        if index > 0 {
            currentIndex = index - 1
        } else if repeatMode == .all {
            if let previousRound, !previousRound.isEmpty {
                let round = order
                order = previousRound
                nextRound = round
            }
            currentIndex = order.count - 1
        }
        return current
    }

    @discardableResult
    public mutating func jump(to id: Int) -> Entry? {
        guard let index = order.firstIndex(where: { $0.id == id }) else { return nil }
        currentIndex = index
        return current
    }

    public var hasNext: Bool {
        guard let currentIndex else { return false }
        return currentIndex + 1 < order.count || repeatMode == .all
    }
}

