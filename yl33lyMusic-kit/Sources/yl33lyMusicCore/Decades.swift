import Foundation
import LibraryStore

public nonisolated struct Decade: Sendable, Identifiable, Equatable {
    public var startYear: Int
    public var trackIDs: [String]
    public var coverIDs: [String]
    public var duration: Int

    public var id: Int { startYear }

    public var title: String {
        let short = String(format: "%02d", startYear % 100)
        return String(localized: "’\(short)s")
    }

    public var spokenTitle: String {
        let year = String(startYear)
        return String(localized: "The \(year)s")
    }

    public static let startYears = [1980, 1990, 2000, 2010, 2020]
    public static let minimumSongs = 10

    @concurrent
    public static func arrange(_ tracks: [TrackRow]) async -> [Decade] {
        group(tracks)
    }

    public static func group(_ tracks: [TrackRow], minimumSongs: Int = Decade.minimumSongs) -> [Decade] {
        var buckets: [Int: [TrackRow]] = [:]
        for track in tracks where track.year > 0 {
            let start = track.year - track.year % 10
            guard startYears.contains(start) else { continue }
            buckets[start, default: []].append(track)
        }
        return startYears.compactMap { start in
            guard let rows = buckets[start], rows.count >= max(minimumSongs, 1) else { return nil }
            return Decade(
                startYear: start,
                trackIDs: rows.sorted(by: isChronological).map(\.id),
                coverIDs: covers(of: rows),
                duration: rows.reduce(0) { $0 + $1.duration }
            )
        }
    }

    private static func covers(of rows: [TrackRow]) -> [String] {
        var plays: [String: Int] = [:]
        var songs: [String: Int] = [:]
        for row in rows {
            guard let cover = row.coverArt else { continue }
            plays[cover, default: 0] += row.playCount
            songs[cover, default: 0] += 1
        }
        return Array(
            plays.keys
                .sorted { first, second in
                    let firstRank = (plays[first] ?? 0, songs[first] ?? 0)
                    let secondRank = (plays[second] ?? 0, songs[second] ?? 0)
                    if firstRank != secondRank { return firstRank > secondRank }
                    return first < second
                }
                .prefix(coverLimit)
        )
    }

    private static func isChronological(_ first: TrackRow, _ second: TrackRow) -> Bool {
        if first.year != second.year { return first.year < second.year }
        if first.albumSort != second.albumSort { return first.albumSort < second.albumSort }
        if first.albumID != second.albumID { return (first.albumID ?? "") < (second.albumID ?? "") }
        if first.discNumber != second.discNumber { return first.discNumber < second.discNumber }
        if first.trackNumber != second.trackNumber { return first.trackNumber < second.trackNumber }
        return first.id < second.id
    }

    private static let coverLimit = 4
}
