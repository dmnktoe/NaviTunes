import Foundation
import Testing
@testable import NavidromeKit

@Suite("Lyrics")
struct LyricsTests {
    private func structured(
        lang: String = "eng", synced: Bool, offset: Int = 0, lines: [(start: Int?, value: String)]
    ) throws -> StructuredLyrics {
        var object: [String: Any] = ["lang": lang, "synced": synced, "offset": offset]
        object["line"] = lines.map { line -> [String: Any] in
            var entry: [String: Any] = ["value": line.value]
            if let start = line.start { entry["start"] = start }
            return entry
        }
        let data = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(StructuredLyrics.self, from: data)
    }

    @Test("Plain lyrics keep their lines and have no current line")
    func plain() throws {
        let lyrics = Lyrics(try structured(synced: false, lines: [(nil, "One"), (nil, "Two")]))
        #expect(!lyrics.isSynced)
        #expect(lyrics.lines.map(\.text) == ["One", "Two"])
        #expect(lyrics.lines.allSatisfy { $0.start == nil })
        #expect(lyrics.currentLineIndex(at: 10) == nil)
    }

    @Test("Synced lyrics convert milliseconds to seconds and sort the lines")
    func synced() throws {
        let lyrics = Lyrics(try structured(synced: true, lines: [(2000, "B"), (0, "A"), (4500, "C")]))
        #expect(lyrics.isSynced)
        #expect(lyrics.lines.map(\.text) == ["A", "B", "C"])
        #expect(lyrics.lines.map(\.start) == [0, 2, 4.5])
        #expect(lyrics.lines.map(\.id) == [0, 1, 2])
    }

    @Test("The current line is the last one that has started")
    func currentLine() throws {
        let lyrics = Lyrics(try structured(synced: true, lines: [(1000, "A"), (2000, "B"), (3000, "C"), (4000, "D")]))
        #expect(lyrics.currentLineIndex(at: 0.5) == nil, "Before the first line")
        #expect(lyrics.currentLineIndex(at: 1) == 0, "Exactly at the start")
        #expect(lyrics.currentLineIndex(at: 1.999) == 0)
        #expect(lyrics.currentLineIndex(at: 2) == 1)
        #expect(lyrics.currentLineIndex(at: 3.5) == 2)
        #expect(lyrics.currentLineIndex(at: 400) == 3, "After the last line")
    }

    @Test("A single line and identical times")
    func edgeCases() throws {
        let single = Lyrics(try structured(synced: true, lines: [(500, "Only")]))
        #expect(single.currentLineIndex(at: 0.4) == nil)
        #expect(single.currentLineIndex(at: 0.5) == 0)

        let same = Lyrics(try structured(synced: true, lines: [(1000, "A"), (1000, "B"), (2000, "C")]))
        #expect(same.lines.map(\.text) == ["A", "B", "C"], "Same time: original order")
        #expect(same.currentLineIndex(at: 1.5) == 1, "The later of two lines with the same time")
    }

    @Test("A positive offset shows the lines earlier")
    func offset() throws {
        let earlier = Lyrics(try structured(synced: true, offset: 500, lines: [(1000, "A"), (2000, "B")]))
        #expect(earlier.lines.map(\.start) == [0.5, 1.5])
        #expect(earlier.currentLineIndex(at: 1.6) == 1)

        let later = Lyrics(try structured(synced: true, offset: -500, lines: [(0, "A"), (1000, "B")]))
        #expect(later.lines.map(\.start) == [0.5, 1.5])
        #expect(later.currentLineIndex(at: 0.2) == nil)

        let clamped = Lyrics(try structured(synced: true, offset: 800, lines: [(300, "A")]))
        #expect(clamped.lines.first?.start == 0, "Never before the start of the track")
    }

    @Test("A synced line without a time takes the time of the line before")
    func missingTime() throws {
        let lyrics = Lyrics(try structured(synced: true, lines: [(1000, "A"), (nil, "B"), (3000, "C")]))
        #expect(lyrics.lines.map(\.start) == [1, 1, 3])
        #expect(lyrics.isSynced)
    }

    @Test("Synced without any times counts as plain")
    func syncedWithoutTimes() throws {
        let lyrics = Lyrics(try structured(synced: true, lines: [(nil, "A")]))
        #expect(!lyrics.isSynced)
    }

    @Test("Empty text")
    func empty() throws {
        #expect(Lyrics(try structured(synced: false, lines: [(nil, " "), (nil, "")])).isEmpty)
        #expect(!Lyrics(try structured(synced: false, lines: [(nil, "La")])).isEmpty)
    }

    @Test("Best of several: text, then synced, then language, then length")
    func best() throws {
        let plainGerman = try structured(lang: "deu", synced: false, lines: [(nil, "Eins"), (nil, "Zwei"), (nil, "Drei")])
        let syncedEnglish = try structured(lang: "eng", synced: true, lines: [(0, "One")])
        let syncedGerman = try structured(lang: "deu", synced: true, lines: [(0, "Eins")])
        let empty = try structured(lang: "deu", synced: true, lines: [])

        #expect(Lyrics.best(of: [], preferredLanguages: ["de-DE"]) == nil)
        #expect(Lyrics.best(of: [empty], preferredLanguages: ["de-DE"]) == nil)
        #expect(Lyrics.best(of: [empty, plainGerman], preferredLanguages: ["de-DE"]) == plainGerman)
        #expect(Lyrics.best(of: [plainGerman, syncedEnglish], preferredLanguages: ["de-DE"]) == syncedEnglish)
        #expect(Lyrics.best(of: [syncedEnglish, syncedGerman], preferredLanguages: ["de-DE", "en"]) == syncedGerman)
        #expect(Lyrics.best(of: [syncedGerman, syncedEnglish], preferredLanguages: ["en-US"]) == syncedEnglish)

        let longer = try structured(lang: "xxx", synced: false, lines: [(nil, "A"), (nil, "B")])
        let shorter = try structured(lang: "und", synced: false, lines: [(nil, "A")])
        #expect(Lyrics.best(of: [shorter, longer], preferredLanguages: ["fr"]) == longer)
    }
}

