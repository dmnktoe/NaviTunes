/// The queue: which songs play in which order.
///
/// Pure logic without audio. The list always has two orders: the source order (`list`, as the songs were
/// added) and the playback order (`order`). Without shuffle both are the same.
public struct PlayQueue: Sendable, Equatable {
    /// A slot in the queue. The same song may appear more than once, hence its own identifier.
    public struct Entry: Sendable, Hashable, Identifiable {
        public let id: Int
        public let trackID: String
    }

    public enum RepeatMode: String, Sendable, CaseIterable, Codable {
        case off
        /// After the last song the queue starts over.
        case all
        /// The current song repeats until you skip.
        case one
    }

    private var list: [Entry] = []
    /// Playback order.
    public private(set) var order: [Entry] = [] {
        didSet {
            nextRound = nil
            previousRound = nil
        }
    }
    /// The already drawn order of the next round (only with "Repeat All" and shuffle).
    private var nextRound: [Entry]?
    /// The order of the round that ended last, so that Previous at the start of a round goes back to the song
    /// that really played before (with shuffle, each round has its own order). Forgotten when the queue changes.
    private var previousRound: [Entry]?
    /// Index of the current song in `order`.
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

    /// What comes after the current song (without repeating from the start).
    public var upcoming: ArraySlice<Entry> {
        guard let currentIndex else { return order[...] }
        return order[(currentIndex + 1)...]
    }

    // MARK: - Filling

    /// Replaces the queue.
    /// - Parameter index: this song plays first; `nil` starts at the beginning (with shuffle, with any song).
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

    /// Inserts songs right after the current one. Returns the new slots.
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

    /// Appends songs at the end.
    @discardableResult
    public mutating func append(_ trackIDs: [String]) -> [Entry] {
        let entries = makeEntries(trackIDs)
        list.append(contentsOf: entries)
        order.append(contentsOf: entries)
        return entries
    }

    /// Removes slots. The current song stays, even if it is included.
    public mutating func remove(_ ids: Set<Int>) {
        let current = current
        let doomed = ids.subtracting(current.map { [$0.id] } ?? [])
        guard !doomed.isEmpty else { return }
        list.removeAll { doomed.contains($0.id) }
        order.removeAll { doomed.contains($0.id) }
        currentIndex = current.flatMap { order.firstIndex(of: $0) }
    }

    /// Removes everything that would come after the current song.
    public mutating func removeUpcoming() {
        remove(Set(upcoming.map(\.id)))
    }

    public mutating func removeAll() {
        list = []
        order = []
        currentIndex = nil
    }

    /// The order the songs were added in (the same as `order` without shuffle).
    public var sourceOrder: [Entry] { list }

    /// Puts back a saved queue (after a restart).
    /// - Parameters:
    ///   - trackIDs: the playback order.
    ///   - sourceTrackIDs: the order the songs were added in, only when shuffled. If it doesn't hold
    ///     the same songs as `trackIDs`, the playback order counts as the source order.
    ///   - index: the current song in `trackIDs`; `nil` or out of range starts at the beginning.
    public mutating func restore(order trackIDs: [String], source sourceTrackIDs: [String]?, currentIndex index: Int?, shuffled: Bool) {
        let entries = makeEntries(trackIDs)
        var source = entries
        if shuffled, let sourceTrackIDs, sourceTrackIDs.count == entries.count {
            // The same song may appear more than once: each source slot takes the next unused entry.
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

    /// Toggles shuffle. The current song keeps playing: turning it on puts everything else after it in
    /// random order, turning it off continues in the source order.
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

    /// Starts at the beginning if nothing is playing yet.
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

    /// Advances to the next song.
    /// - Parameter manually: `true` for the Next button, `false` at the end of a song. "Repeat One" only
    ///   applies at the end of a song; whoever skips wants to move on.
    /// - Returns: what is playing now; `nil` at the end of the queue.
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

    /// What would come next by itself at the end of the current song, without advancing.
    /// If a new shuffled round begins after it, that round's order is drawn here already, so that
    /// `advance` later returns exactly this song.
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
            // New round, new order; just not the same song again right away.
            round.shuffle(using: &generator)
            if round[0] == last {
                round.swapAt(0, Int.random(in: 1..<round.count, using: &generator))
            }
        }
        nextRound = round
        return round
    }

    /// Goes back to the previous song. At the start it stays on the first one, unless the queue repeats.
    @discardableResult
    public mutating func goBack() -> Entry? {
        guard let index = currentIndex else { return nil }
        if index > 0 {
            currentIndex = index - 1
        } else if repeatMode == .all {
            if let previousRound, !previousRound.isEmpty {
                // Back into the round before; going forward again returns to the round we came from.
                let round = order
                order = previousRound
                nextRound = round
            }
            currentIndex = order.count - 1
        }
        return current
    }

    /// Jumps to a slot of the queue.
    @discardableResult
    public mutating func jump(to id: Int) -> Entry? {
        guard let index = order.firstIndex(where: { $0.id == id }) else { return nil }
        currentIndex = index
        return current
    }

    /// `true` if Next would still find something to play.
    public var hasNext: Bool {
        guard let currentIndex else { return false }
        return currentIndex + 1 < order.count || repeatMode == .all
    }
}
