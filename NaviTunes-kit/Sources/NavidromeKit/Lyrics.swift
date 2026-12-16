import Foundation

/// Lyrics ready to show: plain lines, or lines with the time they start at.
///
/// Built from the `StructuredLyrics` the server returns. Timed lines already include the offset, are in
/// order, and the current line for a playback position is found by binary search, so asking several times
/// a second is cheap even for long texts.
public struct Lyrics: Sendable, Hashable {
    public struct Line: Sendable, Hashable, Identifiable {
        /// Position in the text; stable for the same lyrics.
        public let id: Int
        public let text: String
        /// Seconds since the start of the track when the line begins; `nil` for plain lyrics.
        public let start: TimeInterval?

        public init(id: Int, text: String, start: TimeInterval?) {
            self.id = id
            self.text = text
            self.start = start
        }
    }

    public let lines: [Line]
    /// Every line has a start time.
    public let isSynced: Bool

    public init(lines: [Line], isSynced: Bool) {
        self.lines = lines
        self.isSynced = isSynced
    }

    /// Converts the server's lyrics.
    ///
    /// The offset follows the LRC convention Navidrome takes it from: a positive offset shows the lines
    /// earlier. A synced line without a time keeps the time of the line before it.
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
        // Stable: lines with the same time keep their order.
        let ordered = timed.enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }
        lines = ordered.enumerated().map { index, entry in
            Line(id: index, text: entry.element.text, start: Double(max(entry.element.start, 0)) / 1000)
        }
        isSynced = true
    }

    /// `true` if there is no text worth showing.
    public var isEmpty: Bool {
        !lines.contains { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Index of the line being sung at `position` (seconds): the last line that has started.
    /// `nil` before the first line and for plain lyrics.
    public func currentLineIndex(at position: TimeInterval) -> Int? {
        guard isSynced, let first = lines.first?.start, position >= first else { return nil }
        var low = 0
        var high = lines.count - 1
        // Invariant: lines[low] has started; the answer lies in low...high.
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

    /// The most useful of several lyrics for the same track: with text before without, synced before
    /// plain, a preferred language before others, then the longest.
    /// - Parameter preferredLanguages: Language identifiers such as `de-DE` or `en`, most preferred first.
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
            // ISO 639-2 codes (`deu`, `eng`) start with the two-letter code of the same language.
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
