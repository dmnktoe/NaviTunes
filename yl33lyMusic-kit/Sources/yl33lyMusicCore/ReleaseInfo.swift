import Foundation
import LibraryStore
import NavidromeKit

public nonisolated struct ReleaseInfo: Sendable, Hashable {
    public enum Kind: Sendable, Hashable {
        case album
        case single
        case ep
        case live
        case compilation

        public var title: String {
            switch self {
            case .album: String(localized: "Album")
            case .single: String(localized: "Single")
            case .ep: String(localized: "EP")
            case .live: String(localized: "Live")
            case .compilation: String(localized: "Compilation")
            }
        }
    }

    public let kind: Kind
    public let year: Int?
    public let date: String?
    public let copyright: String?

    public init(release: Album?, album: AlbumRow?) {
        let types = Set(release?.releaseTypes.map { $0.lowercased() } ?? [])
        if types.contains("compilation") || release?.isCompilation == true || album?.isCompilation == true {
            kind = .compilation
        } else if types.contains("single") {
            kind = .single
        } else if types.contains("ep") {
            kind = .ep
        } else if types.contains("live") {
            kind = .live
        } else {
            kind = .album
        }

        let year: Int?
        if let released = release?.releaseDate?.year ?? release?.originalReleaseDate?.year {
            year = released
        } else if let album, album.year > 0 {
            year = album.year
        } else {
            year = nil
        }
        self.year = year

        date = Self.dateText(release?.releaseDate ?? release?.originalReleaseDate)

        let labels = release?.recordLabels.filter { !$0.isEmpty } ?? []
        if labels.isEmpty {
            copyright = nil
        } else {
            let names = labels.joined(separator: ", ")
            copyright = year.map { "℗ \($0) \(names)" } ?? "℗ \(names)"
        }
    }

    private static func dateText(_ date: PartialDate?) -> String? {
        guard let date, let year = date.year else { return nil }
        var components = DateComponents(calendar: .current, year: year, month: date.month, day: date.day)
        components.hour = 12
        guard let day = components.date else { return String(year) }
        if date.month != nil, date.day != nil { return day.formatted(date: .long, time: .omitted) }
        if date.month != nil { return day.formatted(.dateTime.month(.wide).year()) }
        return String(year)
    }
}
