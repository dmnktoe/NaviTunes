import Foundation

/// Schlüssel zum Sortieren und Suchen: Kleinbuchstaben, ohne Akzente, ohne führenden Artikel.
public enum SortKey {
    /// „The Beatles“ → „beatles“, „Ünïcödé Ärger“ → „unicode arger“.
    public static func make(_ name: String, ignoring articles: [String] = []) -> String {
        var key = fold(name)
        for article in articles {
            let prefix = fold(article) + " "
            if key.hasPrefix(prefix), key.count > prefix.count {
                key.removeFirst(prefix.count)
                break
            }
        }
        return key
    }

    /// Fasst mehrere Felder zu einem durchsuchbaren Text zusammen.
    public static func searchText(_ parts: [String?]) -> String {
        var seen = Set<String>()
        return parts
            .compactMap { $0.map(fold) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
            .joined(separator: " ")
    }

    /// Bringt einen Suchbegriff in dieselbe Form wie `searchText`.
    public static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
