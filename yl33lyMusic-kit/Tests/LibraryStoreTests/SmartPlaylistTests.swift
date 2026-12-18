import Foundation
import Testing
@testable import LibraryStore

@Suite("Smart playlists")
struct SmartPlaylistTests {
    private let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private let day: TimeInterval = 86_400

    private func track(
        _ id: String, title: String = "Song", artist: String = "Artist", album: String = "Album",
        genre: String = "", year: Int = 0, trackNumber: Int = 0, discNumber: Int = 1, duration: Int = 0,
        suffix: String = "", bitRate: Int = 0, rating: Int = 0, isStarred: Bool = false, playCount: Int = 0,
        dateAdded: Date? = nil, lastPlayed: Date? = nil
    ) -> TrackRow {
        TrackRow(
            id: id, title: title, artist: artist, album: album, albumID: "al-" + album, albumArtist: artist,
            albumArtistID: nil, genre: genre, year: year, trackNumber: trackNumber, discNumber: discNumber,
            duration: duration, suffix: suffix, bitRate: bitRate, rating: rating, isStarred: isStarred,
            playCount: playCount, dateAdded: dateAdded, lastPlayed: lastPlayed
        )
    }

    private func rule(
        _ field: SmartPlaylistRule.Field, _ comparison: SmartPlaylistRule.Operator,
        text: String = "", number: Int = 0, upperBound: Int = 0, date: Date? = nil
    ) -> SmartPlaylistRule {
        SmartPlaylistRule(
            field: field, comparison: comparison,
            value: SmartPlaylistRule.Value(text: text, number: number, upperBound: upperBound, date: date ?? now)
        )
    }

    private func matching(_ rules: [SmartPlaylistRule], match: SmartPlaylistDefinition.Match = .all, in tracks: [TrackRow]) -> Set<String> {
        let definition = SmartPlaylistDefinition(name: "Test", match: match, rules: rules)
        return Set(definition.trackIDs(in: tracks, now: now))
    }

    // MARK: - Rules

    @Test("Text rules fold case and accents like the search")
    func textFolding() {
        let tracks = [track("a", title: "Café del Mar"), track("b", title: "CAFE"), track("c", title: "Tea")]
        #expect(matching([rule(.title, .contains, text: "cafe")], in: tracks) == ["a", "b"])
        #expect(matching([rule(.title, .doesNotContain, text: "Café")], in: tracks) == ["c"])
        #expect(matching([rule(.title, .equals, text: "  café ")], in: tracks) == ["b"])
        #expect(matching([rule(.title, .notEquals, text: "cafe")], in: tracks) == ["a", "c"])
        #expect(matching([rule(.title, .beginsWith, text: "CAF")], in: tracks) == ["a", "b"])
    }

    @Test("Empty text: contains and begins with match everything, is matches empty fields")
    func emptyText() {
        let tracks = [track("a", genre: "Jazz"), track("b")]
        #expect(matching([rule(.genre, .contains)], in: tracks) == ["a", "b"])
        #expect(matching([rule(.genre, .doesNotContain)], in: tracks).isEmpty)
        #expect(matching([rule(.genre, .beginsWith)], in: tracks) == ["a", "b"])
        #expect(matching([rule(.genre, .equals)], in: tracks) == ["b"])
    }

    @Test("Genre rules look at every genre of a track")
    func severalGenres() {
        var both = track("both", genre: "Rock")
        both.genresJoined = GenreList.join(["Rock", "Jazz"])
        let tracks = [both, track("rock", genre: "Rock"), track("jazz", genre: "Jazz")]
        #expect(matching([rule(.genre, .equals, text: "jazz")], in: tracks) == ["both", "jazz"])
        #expect(matching([rule(.genre, .notEquals, text: "Jazz")], in: tracks) == ["rock"])
        #expect(matching([rule(.genre, .doesNotContain, text: "roc")], in: tracks) == ["jazz"])
    }

    @Test("Artist, album, album artist and format are matched")
    func otherTextFields() {
        let tracks = [
            track("a", artist: "Miles Davis", album: "Kind of Blue", suffix: "flac"),
            track("b", artist: "John Coltrane", album: "Blue Train", suffix: "mp3"),
        ]
        #expect(matching([rule(.artist, .beginsWith, text: "miles")], in: tracks) == ["a"])
        #expect(matching([rule(.album, .contains, text: "blue")], in: tracks) == ["a", "b"])
        #expect(matching([rule(.albumArtist, .equals, text: "john coltrane")], in: tracks) == ["b"])
        #expect(matching([rule(.format, .equals, text: "FLAC")], in: tracks) == ["a"])
    }

    @Test("Number rules: is, greater than, less than, in range")
    func numbers() {
        let tracks = [
            track("one", year: 1959, duration: 300, bitRate: 320, rating: 1, playCount: 0),
            track("four", year: 1964, duration: 120, bitRate: 1000, rating: 4, playCount: 7),
            track("five", year: 1970, duration: 600, bitRate: 128, rating: 5, playCount: 2),
        ]
        #expect(matching([rule(.rating, .greaterThan, number: 3)], in: tracks) == ["four", "five"])
        #expect(matching([rule(.rating, .equals, number: 4)], in: tracks) == ["four"])
        #expect(matching([rule(.playCount, .lessThan, number: 1)], in: tracks) == ["one"])
        #expect(matching([rule(.year, .inRange, number: 1960, upperBound: 1970)], in: tracks) == ["four", "five"])
        #expect(matching([rule(.year, .inRange, number: 1965, upperBound: 1959)], in: tracks) == ["one", "four"])
        #expect(matching([rule(.duration, .greaterThan, number: 299)], in: tracks) == ["one", "five"])
        #expect(matching([rule(.bitRate, .lessThan, number: 320)], in: tracks) == ["five"])
    }

    @Test("Date rules: in and not in the last days, before, after")
    func dates() {
        let tracks = [
            track("new", dateAdded: now.addingTimeInterval(-10 * day), lastPlayed: now.addingTimeInterval(-day)),
            track("old", dateAdded: now.addingTimeInterval(-200 * day), lastPlayed: now.addingTimeInterval(-100 * day)),
            track("never", dateAdded: nil, lastPlayed: nil),
        ]
        #expect(matching([rule(.dateAdded, .inLast, number: 90)], in: tracks) == ["new"])
        #expect(matching([rule(.dateAdded, .notInLast, number: 90)], in: tracks) == ["old", "never"])
        #expect(matching([rule(.lastPlayed, .notInLast, number: 30)], in: tracks) == ["old", "never"])
        let cutoff = now.addingTimeInterval(-50 * day)
        #expect(matching([rule(.dateAdded, .before, date: cutoff)], in: tracks) == ["old"])
        #expect(matching([rule(.dateAdded, .after, date: cutoff)], in: tracks) == ["new"])
    }

    @Test("Favorite is true or false")
    func favorite() {
        let tracks = [track("star", isStarred: true), track("plain")]
        #expect(matching([rule(.favorite, .isTrue)], in: tracks) == ["star"])
        #expect(matching([rule(.favorite, .isFalse)], in: tracks) == ["plain"])
    }

    @Test("All rules or any rule; without rules every track")
    func allOrAny() {
        let tracks = [
            track("jazz4", genre: "Jazz", rating: 4),
            track("jazz1", genre: "Jazz", rating: 1),
            track("rock5", genre: "Rock", rating: 5),
            track("pop0", genre: "Pop"),
        ]
        let rules = [rule(.genre, .contains, text: "jazz"), rule(.rating, .greaterThan, number: 3)]
        #expect(matching(rules, match: .all, in: tracks) == ["jazz4"])
        #expect(matching(rules, match: .any, in: tracks) == ["jazz4", "jazz1", "rock5"])
        #expect(matching([], match: .all, in: tracks).count == 4)
        #expect(matching([], match: .any, in: tracks).count == 4)
    }

    @Test("An operator that does not fit the field matches nothing")
    func unfittingOperator() {
        var mismatched = rule(.title, .contains, text: "a")
        let data = try? JSONEncoder().encode(mismatched)
        let text = data.flatMap { String(data: $0, encoding: .utf8) }?.replacingOccurrences(of: "\"contains\"", with: "\"isTrue\"")
        if let text, let decoded = try? JSONDecoder().decode(SmartPlaylistRule.self, from: Data(text.utf8)) {
            mismatched = decoded
        }
        #expect(mismatched.comparison == .isTrue)
        #expect(!mismatched.matches(track("a", title: "abc"), now: now))
    }

    @Test("Changing the field keeps a fitting operator and replaces one that does not fit")
    func changingField() {
        var rule = SmartPlaylistRule(field: .title, comparison: .equals)
        rule.field = .year
        #expect(rule.comparison == .equals)
        rule.field = .dateAdded
        #expect(rule.comparison == .inLast)
        rule.field = .favorite
        #expect(rule.comparison == .isTrue)
        #expect(SmartPlaylistRule(field: .rating, comparison: .contains).comparison == .equals)
        for field in SmartPlaylistRule.Field.allCases {
            #expect(!field.kind.operators.isEmpty)
        }
    }

    // MARK: - Limit and order

    @Test("Jazz, rated four or more, added in the last 90 days, at most 2, most played first")
    func example() {
        let recent = now.addingTimeInterval(-30 * day)
        let tracks = [
            track("a", genre: "Jazz", rating: 4, playCount: 3, dateAdded: recent),
            track("b", genre: "Jazz", rating: 5, playCount: 9, dateAdded: recent),
            track("c", genre: "Jazz", rating: 5, playCount: 6, dateAdded: recent),
            track("d", genre: "Jazz", rating: 5, playCount: 99, dateAdded: now.addingTimeInterval(-120 * day)),
            track("e", genre: "Rock", rating: 5, playCount: 50, dateAdded: recent),
            track("f", genre: "Jazz", rating: 3, playCount: 40, dateAdded: recent),
        ]
        let definition = SmartPlaylistDefinition(
            name: "Jazz",
            rules: [
                rule(.genre, .contains, text: "Jazz"),
                rule(.rating, .greaterThan, number: 3),
                rule(.dateAdded, .inLast, number: 90),
            ],
            limit: 2,
            order: .field(.playCount, descending: true)
        )
        #expect(definition.trackIDs(in: tracks, now: now) == ["b", "c"])

        var unlimited = definition
        unlimited.limit = nil
        #expect(unlimited.trackIDs(in: tracks, now: now) == ["b", "c", "a"])
        unlimited.order = .field(.playCount, descending: false)
        #expect(unlimited.trackIDs(in: tracks, now: now) == ["a", "c", "b"])
        unlimited.limit = 0
        #expect(unlimited.trackIDs(in: tracks, now: now).isEmpty)
    }

    @Test("Random order is the same for the same seed and keeps its order when tracks are added")
    func randomOrder() {
        let tracks = (1...40).map { track("t\($0)") }
        let shuffled = SmartPlaylistDefinition(name: "Random", order: .random(seed: 42))
        let first = shuffled.trackIDs(in: tracks, now: now)
        #expect(Set(first) == Set(tracks.map(\.id)))
        #expect(first == shuffled.trackIDs(in: tracks.reversed(), now: now))
        #expect(first != tracks.map(\.id))

        let other = SmartPlaylistDefinition(name: "Random", order: .random(seed: 7))
        #expect(other.trackIDs(in: tracks, now: now) != first)

        let more = shuffled.trackIDs(in: tracks + [track("extra")], now: now)
        #expect(more.filter { $0 != "extra" } == first)

        var limited = shuffled
        limited.limit = 5
        #expect(limited.trackIDs(in: tracks, now: now) == Array(first.prefix(5)))
    }

    // MARK: - Storage

    @Test("Definitions survive a save and load")
    func fileRoundTrip() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SmartPlaylistTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = SmartPlaylistFile(url: directory.appending(path: "smart-playlists.json"))
        #expect(file.load().isEmpty)

        let definitions = [
            SmartPlaylistDefinition(
                name: "Jazz", match: .any,
                rules: [rule(.genre, .contains, text: "Jazz"), rule(.year, .inRange, number: 1950, upperBound: 1969)],
                limit: 50, order: .field(.playCount, descending: true)
            ),
            SmartPlaylistDefinition(name: "Shuffle", rules: [rule(.favorite, .isTrue)], order: .random(seed: 123_456)),
        ]
        try file.save(definitions)
        #expect(file.load() == definitions)
    }

    @Test("An unreadable file is set aside instead of being overwritten")
    func unreadableFile() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "SmartPlaylistTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "smart-playlists.json")
        try Data("{\"version\": 99, \"playlists\": []}".utf8).write(to: url)

        let file = SmartPlaylistFile(url: url)
        #expect(file.load().isEmpty)
        #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
        let aside = directory.appending(path: "smart-playlists.unreadable.json")
        #expect(FileManager.default.fileExists(atPath: aside.path(percentEncoded: false)))
    }

    @Test("The file lives in the server's support directory")
    func fileLocation() {
        let support = URL(filePath: "/tmp/yl33lyMusic/Libraries/abc")
        let location = LibraryLocation(serverID: "abc", supportDirectory: support, cachesDirectory: URL(filePath: "/tmp/c"))
        #expect(SmartPlaylistFile(location: location).url == support.appending(path: "smart-playlists.json"))
    }

    // MARK: - Built-in lists

    @Test("Favorites: starred tracks in library order")
    func builtInFavorites() {
        let tracks = [
            track("z", artist: "Zappa", isStarred: true),
            track("plain", artist: "Abba"),
            track("a2", artist: "Abba", album: "B", isStarred: true),
            track("a1", artist: "Abba", album: "A", isStarred: true),
        ]
        #expect(BuiltInSmartListRules.favorites(in: tracks) == ["a1", "a2", "z"])
    }

    @Test("Recently added: newest first, within an album in album order, at most 200")
    func builtInRecentlyAdded() {
        let newer = now
        let older = now.addingTimeInterval(-day)
        let tracks = [
            track("old", dateAdded: older),
            track("none"),
            track("b2", album: "B", trackNumber: 2, dateAdded: newer),
            track("b1", album: "B", trackNumber: 1, dateAdded: newer),
            track("a9", album: "A", trackNumber: 1, discNumber: 2, dateAdded: newer),
            track("a1", album: "A", trackNumber: 9, dateAdded: newer),
        ]
        #expect(BuiltInSmartListRules.recentlyAdded(in: tracks) == ["a1", "a9", "b1", "b2", "old"])

        let many = (0..<250).map { track("t\($0)", dateAdded: now.addingTimeInterval(TimeInterval($0))) }
        let recent = BuiltInSmartListRules.recentlyAdded(in: many)
        #expect(recent.count == BuiltInSmartListRules.recentLimit)
        #expect(recent.first == "t249")
    }

    @Test("Recently played: last played first, never played left out")
    func builtInRecentlyPlayed() {
        let tracks = [
            track("yesterday", lastPlayed: now.addingTimeInterval(-day)),
            track("never"),
            track("today", lastPlayed: now),
        ]
        #expect(BuiltInSmartListRules.recentlyPlayed(in: tracks, since: nil) == ["today", "yesterday"])
    }

    @Test("Recently played: songs played before the history was cleared are left out")
    func builtInRecentlyPlayedSinceClearing() {
        let tracks = [
            track("yesterday", lastPlayed: now.addingTimeInterval(-day)),
            track("today", lastPlayed: now),
        ]
        let cleared = now.addingTimeInterval(-day / 2)
        #expect(BuiltInSmartListRules.recentlyPlayed(in: tracks, since: cleared) == ["today"])
        #expect(BuiltInSmartListRules.recentlyPlayed(in: tracks, since: now).isEmpty)
    }

    @Test("Most played: at most 25, ties by title")
    func builtInMostPlayed() {
        let tracks = [
            track("never", title: "A", playCount: 0),
            track("b", title: "Beta", playCount: 5),
            track("a", title: "Alpha", playCount: 5),
            track("top", title: "Zulu", playCount: 9),
        ]
        #expect(BuiltInSmartListRules.mostPlayed(in: tracks) == ["top", "a", "b"])
        let many = (1...30).map { track("t\($0)", playCount: $0) }
        #expect(BuiltInSmartListRules.mostPlayed(in: many).count == BuiltInSmartListRules.mostPlayedLimit)
    }

    @Test("Top rated: four and five stars, best first, ties by title")
    func builtInTopRated() {
        let tracks = [
            track("three", rating: 3),
            track("b4", title: "Beta", rating: 4),
            track("a4", title: "Alpha", rating: 4),
            track("five", title: "Zulu", rating: 5),
        ]
        #expect(BuiltInSmartListRules.topRated(in: tracks) == ["five", "a4", "b4"])
    }
}

