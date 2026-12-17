import Testing
@testable import LibraryStore

@Suite("Letter index")
struct LetterIndexTests {
    @Test("Letters fold case and diacritics", arguments: [
        ("abba", "A"), ("Zebrahead", "Z"), ("Ärzte", "A"), ("élan", "E"), ("  queen", "Q"), ("ßtadt", "S"),
    ])
    func letter(key: String, expected: String) {
        #expect(LetterIndex.letter(for: key) == expected)
    }

    @Test("Digits, punctuation, other scripts and empty keys go under #", arguments: [
        "2Pac", "(hed) p.e.", "東京事変", "",
    ])
    func other(key: String) {
        #expect(LetterIndex.letter(for: key) == LetterIndex.other)
    }

    @Test("Sections run from A to Z with # last and keep the order within a letter")
    func sections() {
        let names = ["beta", "2nd", "alpha", "Bravo", "東京", "apex"]
        let sections = LetterIndex.sections(names) { $0 }
        #expect(sections.map(\.letter) == ["A", "B", "#"])
        #expect(sections.map(\.items) == [["alpha", "apex"], ["beta", "Bravo"], ["2nd", "東京"]])
    }

    @Test("No items give no sections")
    func empty() {
        #expect(LetterIndex.sections([String]()) { $0 }.isEmpty)
    }
}
