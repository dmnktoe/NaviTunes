import Foundation
import SwiftData

// Die Mediathek liegt bewusst flach vor (keine Beziehungen zwischen den Modellen): Ein Titel trägt
// Album- und Interpretennamen samt Sortierschlüsseln selbst. So lässt sich die Titelliste wie in
// iTunes nach jeder Spalte sortieren und filtern, ohne Verknüpfungen aufzulösen, und der Abgleich
// kann seitenweise schreiben.
//
// Zahlenfelder sind nie optional, `0` bedeutet „unbekannt“: so sortieren sie vorhersehbar.

/// Ein Titel der Mediathek.
@Model
public final class LibraryTrack {
    #Index<LibraryTrack>(
        [\.albumID], [\.albumArtistID], [\.sortTitle], [\.artistSortName], [\.albumSortName], [\.genre]
    )

    @Attribute(.unique) public var id: String

    public var title: String = ""
    public var sortTitle: String = ""

    /// Interpret des Titels (bei Samplern verschieden vom Albuminterpreten).
    public var artistName: String = ""
    public var artistID: String?
    public var artistSortName: String = ""

    public var albumName: String = ""
    public var albumID: String?
    public var albumSortName: String = ""

    public var albumArtistName: String = ""
    public var albumArtistID: String?
    public var albumArtistSortName: String = ""

    public var composer: String?
    public var trackNumber: Int = 0
    public var discNumber: Int = 0
    public var year: Int = 0

    /// Erstes Genre, für Anzeige und Sortierung.
    public var genre: String = ""
    /// Alle Genres in der Form `␟Rock␟Pop␟`, damit sich nach einem einzelnen Genre filtern lässt.
    public var genresJoined: String = ""

    /// Cover-ID des Albums (ein Cover pro Album, nicht pro Titel).
    public var coverArt: String?

    /// Sekunden
    public var duration: Int = 0
    /// Bytes
    public var size: Int = 0
    public var suffix: String = ""
    public var contentType: String?
    /// kbit/s
    public var bitRate: Int = 0
    public var bitDepth: Int = 0
    /// Hz
    public var samplingRate: Int = 0
    public var channelCount: Int = 0
    public var path: String?

    public var playCount: Int = 0
    public var dateAdded: Date?
    public var lastPlayed: Date?
    public var starred: Date?
    /// 0 bis 5 Sterne
    public var rating: Int = 0
    public var bpm: Int = 0
    public var comment: String?
    public var isCompilation: Bool = false

    public var trackGain: Double?
    public var albumGain: Double?
    public var trackPeak: Double?
    public var albumPeak: Double?

    /// Titel, Interpret, Album, Albuminterpret und Genre in Kleinbuchstaben ohne Akzente, für die Sofortsuche.
    public var searchText: String = ""

    public init(id: String) {
        self.id = id
    }

    public var isStarred: Bool { starred != nil }
    public var genres: [String] { GenreList.split(genresJoined) }
}

/// Ein Album der Mediathek.
@Model
public final class LibraryAlbum {
    #Index<LibraryAlbum>([\.artistID], [\.sortName], [\.artistSortName], [\.genre])

    @Attribute(.unique) public var id: String

    public var name: String = ""
    public var sortName: String = ""
    public var artistName: String = ""
    public var artistID: String?
    public var artistSortName: String = ""
    public var coverArt: String?
    public var songCount: Int = 0
    /// Sekunden
    public var duration: Int = 0
    public var playCount: Int = 0
    public var year: Int = 0
    public var genre: String = ""
    public var genresJoined: String = ""
    public var dateAdded: Date?
    public var lastPlayed: Date?
    public var starred: Date?
    public var rating: Int = 0
    public var isCompilation: Bool = false
    public var searchText: String = ""

    public init(id: String) {
        self.id = id
    }

    public var isStarred: Bool { starred != nil }
    public var genres: [String] { GenreList.split(genresJoined) }
}

/// Ein Albuminterpret der Mediathek.
@Model
public final class LibraryArtist {
    #Index<LibraryArtist>([\.sortName])

    @Attribute(.unique) public var id: String

    public var name: String = ""
    public var sortName: String = ""
    public var albumCount: Int = 0
    public var coverArt: String?
    public var starred: Date?
    public var rating: Int = 0
    public var searchText: String = ""

    public init(id: String) {
        self.id = id
    }

    public var isStarred: Bool { starred != nil }
}

/// Ein Genre mit den Zählern des Servers.
@Model
public final class LibraryGenre {
    @Attribute(.unique) public var name: String
    public var sortName: String = ""
    public var songCount: Int = 0
    public var albumCount: Int = 0

    public init(name: String) {
        self.name = name
    }
}

/// Eine Wiedergabeliste samt Reihenfolge ihrer Titel.
@Model
public final class LibraryPlaylist {
    @Attribute(.unique) public var id: String

    public var name: String = ""
    public var sortName: String = ""
    public var comment: String?
    public var owner: String?
    public var isPublic: Bool = false
    /// Intelligente und fremde Wiedergabelisten lassen sich nicht bearbeiten.
    public var isReadOnly: Bool = false
    public var songCount: Int = 0
    /// Sekunden
    public var duration: Int = 0
    public var created: Date?
    public var changed: Date?
    public var coverArt: String?
    /// IDs der Titel in Wiedergabereihenfolge.
    public var trackIDs: [String] = []

    public init(id: String) {
        self.id = id
    }
}

/// Stand des Abgleichs und Summen für die Statusleiste. Es gibt genau einen Datensatz.
@Model
public final class LibraryState {
    static let singletonKey = "state"

    @Attribute(.unique) public var key: String

    /// `lastScan` des Servers zum Zeitpunkt des letzten vollständigen Abgleichs.
    public var lastScan: Date?
    public var lastFullSync: Date?
    public var lastSync: Date?
    public var serverVersion: String?
    /// Artikel, die beim Sortieren übergangen werden („The“, „A“ …), durch Leerzeichen getrennt.
    public var ignoredArticles: String = ""

    public var artistCount: Int = 0
    public var albumCount: Int = 0
    public var trackCount: Int = 0
    /// Gesamtdauer aller Titel in Sekunden.
    public var totalDuration: Int = 0
    /// Gesamtgröße aller Titel in Bytes.
    public var totalSize: Int = 0

    // Aufteilung nach Dateiformat, als drei gleich lange Listen (für die Belegungsanzeige).
    var formatNames: [String] = []
    var formatTrackCounts: [Int] = []
    var formatSizes: [Int] = []

    init() {
        key = Self.singletonKey
    }
}

/// Wie viele Titel und Bytes auf ein Dateiformat entfallen.
public struct FormatUsage: Sendable, Hashable, Identifiable {
    /// Dateiendung in Kleinbuchstaben, z. B. `flac`.
    public var name: String
    public var trackCount: Int
    /// Bytes
    public var size: Int

    public var id: String { name }
}

extension LibraryState {
    /// Belegung nach Dateiformat, größtes zuerst.
    public var formats: [FormatUsage] {
        zip(formatNames, zip(formatTrackCounts, formatSizes))
            .map { FormatUsage(name: $0, trackCount: $1.0, size: $1.1) }
            .sorted { ($0.size, $1.name) > ($1.size, $0.name) }
    }
}

enum GenreList {
    static let separator: Character = "\u{1F}"

    static func join(_ genres: [String]) -> String {
        guard !genres.isEmpty else { return "" }
        return String(separator) + genres.joined(separator: String(separator)) + String(separator)
    }

    static func split(_ joined: String) -> [String] {
        joined.split(separator: separator).map(String.init)
    }

    /// Suchmuster für „enthält genau dieses Genre“.
    static func needle(_ genre: String) -> String {
        String(separator) + genre + String(separator)
    }
}

extension LibraryTrack {
    /// Muster für `genresJoined.contains(…)`, um Titel eines Genres zu finden.
    public static func genreFilter(_ genre: String) -> String { GenreList.needle(genre) }
}

extension LibraryAlbum {
    /// Muster für `genresJoined.contains(…)`, um Alben eines Genres zu finden.
    public static func genreFilter(_ genre: String) -> String { GenreList.needle(genre) }
}
