import Foundation

public struct ArtistCredit: Sendable, Hashable, Identifiable {
    public var key: String
    public var name: String
    public var sortName: String

    public var id: String { key }

    public init(key: String, name: String, sortName: String) {
        self.key = key
        self.name = name
        self.sortName = sortName
    }

    public init(id: String?, name: String, sortName: String) {
        self.init(key: ArtistKey.make(id: id, sortName: sortName), name: name, sortName: sortName)
    }

    static func single(id: String?, name: String, sortName: String) -> [ArtistCredit] {
        name.isEmpty ? [] : [ArtistCredit(id: id, name: name, sortName: sortName)]
    }
}

enum CreditList {
    static let fieldSeparator = "\u{1F}"
    static let recordSeparator = "\u{1E}"

    static func join(_ credits: [ArtistCredit]) -> String {
        credits
            .map { [$0.key, $0.name, $0.sortName].joined(separator: fieldSeparator) }
            .joined(separator: recordSeparator)
    }

    static func split(_ joined: String) -> [ArtistCredit] {
        guard !joined.isEmpty else { return [] }
        return joined.components(separatedBy: recordSeparator).compactMap { record in
            let fields = record.components(separatedBy: fieldSeparator)
            guard fields.count == 3, !fields[0].isEmpty else { return nil }
            return ArtistCredit(key: fields[0], name: fields[1], sortName: fields[2])
        }
    }
}

extension TrackRow {
    public var linkedArtists: [ArtistCredit] {
        guard artistCredits.isEmpty else { return artistCredits }
        return [ArtistCredit(key: albumArtistKey, name: albumArtist, sortName: albumArtistSort)]
    }

    public var creditedArtistNames: String {
        artistCredits.isEmpty ? artist : artistCredits.joinedNames
    }

    public var hasGuestArtists: Bool {
        artistCredits.contains { $0.key != albumArtistKey }
    }

    public func involves(artistKey key: String) -> Bool {
        albumArtistKey == key || artistCredits.contains { $0.key == key }
    }
}

extension [ArtistCredit] {
    public var joinedNames: String {
        count == 2 ? "\(self[0].name) & \(self[1].name)" : map(\.name).joined(separator: ", ")
    }

    public var nameSeparator: String {
        count == 2 ? " & " : ", "
    }
}

extension AlbumRow {
    public func linkedArtists(in tracks: [TrackRow]) -> [ArtistCredit] {
        let name = artist.lowercased()
        var seen = Set<String>()
        let named = tracks.flatMap(\.artistCredits).compactMap { credit -> (credit: ArtistCredit, position: String.Index)? in
            guard !credit.name.isEmpty, seen.insert(credit.key).inserted,
                  let range = name.range(of: credit.name.lowercased()) else { return nil }
            return (credit, range.lowerBound)
        }
        guard named.count > 1 else {
            return [ArtistCredit(key: artistKey, name: artist, sortName: artistSort)]
        }
        return named.sorted { $0.position < $1.position }.map(\.credit)
    }
}
