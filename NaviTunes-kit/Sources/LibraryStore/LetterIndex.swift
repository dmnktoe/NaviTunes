import Foundation

public struct LetterSection<Item>: Identifiable {
    public let letter: String
    public let items: [Item]

    public var id: String { letter }

    public init(letter: String, items: [Item]) {
        self.letter = letter
        self.items = items
    }
}

extension LetterSection: Sendable where Item: Sendable {}

public enum LetterIndex {
    public static let other = "#"

    private static let alphabet = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init))

    public static func letter(for key: String) -> String {
        guard let first = SortKey.fold(key).first else { return other }
        let upper = String(first).uppercased()
        return alphabet.contains(upper) ? upper : other
    }

    public static func sections<Item>(_ items: [Item], key: (Item) -> String) -> [LetterSection<Item>] {
        var buckets: [String: [Item]] = [:]
        for item in items {
            buckets[letter(for: key(item)), default: []].append(item)
        }
        let letters = buckets.keys.filter { $0 != other }.sorted() + (buckets[other] == nil ? [] : [other])
        return letters.map { LetterSection(letter: $0, items: buckets[$0] ?? []) }
    }
}
