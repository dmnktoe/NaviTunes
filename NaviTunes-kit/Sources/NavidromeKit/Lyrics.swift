import Foundation

public struct Lyrics: Sendable, Hashable {
    public struct Line: Sendable, Hashable, Identifiable {
        public let id: Int
        public let text: String
        public let start: TimeInterval?

        public init(id: Int, text: String, start: TimeInterval?) {
            self.id = id
            self.text = text
            self.start = start
        }
    }

    public let lines: [Line]
    public let isSynced: Bool

    public init(lines: [Line], isSynced: Bool) {
        self.lines = lines
        self.isSynced = isSynced
    }

    public init(_ structured: StructuredLyrics) {
        guard structured.isSynced, structured.lines.contains(where: { $0.start != nil }) else {
            lines = structured.lines.enumerated().map { Line(id: $0.offset, text: $0.element.value, start: nil) }
            isSynced = false
            return
        }
        var previous = 0
        var timed: [(start: Int, text: String)] = []
        timed.reserveCapacity(structured.lines.count)
        for line in structured.lines {
            let start = line.start ?? previous
            previous = start
            timed.append((start - structured.offset, line.value))
        }
        let ordered = timed.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
        lines = ordered.enumerated().map { index, entry in
            Line(id: index, text: entry.element.text, start: Double(max(entry.element.start, 0)) / 1000)
        }
        isSynced = true
    }

    public var isEmpty: Bool {
        !lines.contains { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    public func currentLineIndex(at position: TimeInterval) -> Int? {
        guard isSynced, let first = lines.first?.start, position >= first else { return nil }
        var low = 0
        var high = lines.count - 1
        while low < high {
            let middle = (low + high + 1) / 2
            if (lines[middle].start ?? 0) <= position {
                low = middle
            } else {
                high = middle - 1
            }
        }
        return low
    }

    public static func best(
        of candidates: [StructuredLyrics],
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> StructuredLyrics? {
        let codes = preferredLanguages.compactMap { identifier -> String? in
            let code = identifier.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map { $0.lowercased() }
            return code?.isEmpty == false ? code : nil
        }
        func languageRank(_ lyrics: StructuredLyrics) -> Int {
            let language = lyrics.language.lowercased()
            return codes.firstIndex { language == $0 || language.hasPrefix($0) } ?? codes.count
        }
        func hasText(_ lyrics: StructuredLyrics) -> Bool {
            lyrics.lines.contains { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
        func isBetter(_ a: StructuredLyrics, than b: StructuredLyrics) -> Bool {
            if hasText(a) != hasText(b) { return hasText(a) }
            if a.isSynced != b.isSynced { return a.isSynced }
            let (rankA, rankB) = (languageRank(a), languageRank(b))
            if rankA != rankB { return rankA < rankB }
            return a.lines.count > b.lines.count
        }
        var best: StructuredLyrics?
        for candidate in candidates where hasText(candidate) {
            if let current = best, !isBetter(candidate, than: current) { continue }
            best = candidate
        }
        return best
    }
}

